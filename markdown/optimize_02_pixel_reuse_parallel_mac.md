# 方案二：像素重用＋四路 MAC

[回到優化總覽](optimize_Area_Timing_copilot_plan.md)

狀態：**已實作「完整 tile 載入 → 四路 MAC → 四埠輸出」並通過本機驗證；跨組重用、雙 buffer 尚未實作，後端待驗證。** 前版為 [方案一的單 MAC 連續管線](optimize_01_continuous_mac_pipeline.md)。此編號屬於 Area × Time 計畫，不是先前 Slack 紀錄中的結果處理拆拍方案二。

[K3 四路 MAC 互動圖解](k3_four_mac_visualizer.html)：四個 output 各自完整的 9 項、來源 pixel 重用、C0～C33 管線與四埠地址，可逐拍播放；包含邊界 padding 與下一組換列。數值為示例，不是官方 pattern。

## 1. 四路各算一個 Output

以下固定 K=3、圖片內部的四個相鄰 output，先不考慮 padding：

```text
MAC 0 -> product0 -> sum0 -> output(10,10)
MAC 1 -> product1 -> sum1 -> output(10,11)
MAC 2 -> product2 -> sum2 -> output(10,12)
MAC 3 -> product3 -> sum3 -> output(10,13)
```

**跨 output 平行計算，每路各做 9 次乘法；最後保留四個結果，不把四個 sum 相加。**

## 2. 畫出視窗：為什麼只有 18 個像素？

| 要算的 Output | 需要的圖片列 | 需要的圖片欄 |
| --- | --- | --- |
| (10,10) | 9、10、11 | 9、10、11 |
| (10,11) | 9、10、11 | 10、11、12 |
| (10,12) | 9、10、11 | 11、12、13 |
| (10,13) | 9、10、11 | 12、13、14 |

四個視窗合起來，只涵蓋下方 **3 列×6 欄＝18 個不同像素**。p／q／r 表示圖片的不同列，例如 p2 是輸入座標 (9,11)，不是 output：

```text
			   source column
			  9  10  11  12  13  14
		   +------------------------+
source  9  | p0  p1  p2  p3  p4  p5 |
row    10  | q0  q1  q2  q3  q4  q5 |
	   11  | r0  r1  r2  r3  r4  r5 |
		   +------------------------+
```

從上面這一塊資料取出四個完整的 3×3 視窗：

```text
 O0=(10,10)     O1=(10,11)     O2=(10,12)     O3=(10,13)
+----------+  +----------+  +----------+  +----------+
| p0 p1 p2 |  | p1 p2 p3 |  | p2 p3 p4 |  | p3 p4 p5 |
| q0 q1 q2 |  | q1 q2 q3 |  | q2 q3 q4 |  | q3 q4 q5 |
| r0 r1 r2 |  | r1 r2 r3 |  | r2 r3 r4 |  | r3 r4 r5 |
+----------+  +----------+  +----------+  +----------+
```

**各自讀取是 4×9＝36 次，但有重複地址；先保存這 18 個像素，就能供應全部 36 次使用。**

## 3. 畫出運算：為什麼是 9 拍？

Kernel 的權重位置為：

```text
w0 w1 w2
w3 w4 w5
w6 w7 w8
```

假設資料已載入 buffer、每路 II=1。每個運算拍四路共用一個 weight，但使用各自視窗的 pixel：

| 發送拍 | 共用 Weight | MAC 0 | MAC 1 | MAC 2 | MAC 3 |
| --- | --- | --- | --- | --- | --- |
| 1 | w0 | p0 | p1 | **p2** | p3 |
| 2 | w1 | p1 | **p2** | p3 | p4 |
| 3 | w2 | **p2** | p3 | p4 | p5 |
| 4 | w3 | q0 | q1 | q2 | q3 |
| 5 | w4 | q1 | q2 | q3 | q4 |
| 6 | w5 | q2 | q3 | q4 | q5 |
| 7 | w6 | r0 | r1 | r2 | r3 |
| 8 | w7 | r1 | r2 | r3 | r4 |
| 9 | w8 | r2 | r3 | r4 | r5 |

每格代表一次「該 pixel × 該列 weight」，結果進入該路自己的 sum。**9 列×4 路＝36 次乘法：工作量不變，是同時做。**

粗體 p2 顯示像素重用：

```text
SRAM read p2 once -> buffer keeps p2
					   +-> cycle 1: p2 * w0 -> sum2
					   +-> cycle 2: p2 * w1 -> sum1
					   +-> cycle 3: p2 * w2 -> sum0
```

**同拍共用 weight；同一 pixel 跨拍給不同路使用。** 重用的是像素，不是乘積。Weight 本來已在核心暫存器內，收益不是省下逐 tap 從 SRAM 讀 weight 的 cycles。

## 4. 18 次讀取，不等於 9 拍完成

單埠 SRAM 每拍只讀一個像素；tile buffer 是小型暫存器＋選擇邏輯，可同拍提供四個不同像素：

```text
				   1 pixel/cycle
SRAM --------------------------------> tile buffer
										| | | |
				   shared weight ------>| | | |
										v v v v
									   MAC0..3
										| | | |
									   sum0..3
```

| 比較量（四個 K3 Output） | 原本各自讀取、單路 MAC | Tile 重用＋四路 MAC |
| --- | ---: | ---: |
| SRAM 像素讀取 | 36 次 | 18 次 |
| 總乘法工作 | 36 次 | 36 次 |
| 理想乘法發送區段 | 36 拍 | 9 拍 |

**18 是不同像素的數量；9 是乘法發送拍數，不是總 latency。** 先載入再計算的第一版可概念化為：

```text
time -> [18 SRAM read issue cycles] [9 MAC issue cycles] [drain/output]
		 + SRAM response/control latency as required
```

第 9 個運算拍只是送入最後一項，仍要等乘積、累加、rounding、輸出完成；**不能宣稱完整四個 output 只花 9 拍，或精確只需 18＋9＝27 拍。** Buffer 的 mux／走線有面積與 timing 成本；單路也能重用 pixel，四路若供料不足仍會停等。

## 5. 下一步：下一組為什麼只補 12 個？

**以下是後續優化，不是目前 RTL。現在每組仍完整載入 18／28／40 個 tile 位置，padding 位置由 reader 補零、不啟用 SRAM 讀取。**

往右前進四個 output，K3 的 source 範圍如下；每個欄位都包含三列像素：

```text
source col:    9 10 11 12 |13 14|15 16 17 18
first tile:   [-----------|-----]
next tile:               [-----|-----------]
						  keep   load new
						 2 cols   4 cols
```

初次載入 3×6＝18 個；下一組保留兩欄，只補 **3×4＝12 個新像素**。一般式：初始 K×(K+3)、保留 K−1 欄、每組補 4K 個。

| K | 初始不同像素 | 下一組新像素／讀取拍數 | 理想 MAC 發送拍數 |
| --- | ---: | ---: | ---: |
| 3 | 18 | 12 | 9 |
| 4 | 28 | 16 | 16 |
| 5 | 40 | 20 | 25 |

若雙 buffer 已能重疊預取與運算，穩態間隔仍至少受 max(讀取拍數, 運算拍數) 限制；K3 偏向頻寬受限。此為圖片內部的理想下界，**不是實測加速**；padding、列尾、跨列重填與交換成本另計，不能保證四倍總加速。

## 6. 這次實作：真的有複製硬體嗎？

```text
before: SRAM -> aligned pixel/weight -> 1 MAC -> 1 output
after:  SRAM -> tile buffer -> 4 MACs -> 4 outputs
```

**有。這是 data parallelism，並保留各路的 product pipeline；不是單純 retiming，也不是只多開三個輸出埠。**

| 核心更動 | 程式位置 | 實際意義 |
| --- | --- | --- |
| Tile 座標／載入器 | [core.v](../1151_hw3/01_RTL/core.v#L190)、[載入控制](../1151_hw3/01_RTL/core.v#L321) | 單埠 reader 連續讀取；最多 40-byte FF buffer，填滿才允許 MAC |
| 四路硬體 | [g_mac_lane](../1151_hw3/01_RTL/core.v#L392) | 四個乘法資料路徑、四個 product REG、四個 21-bit sum、四路 rounding／result |
| 組座標前進四格 | [POINT 控制](../1151_hw3/01_RTL/core.v#L289) | 每列 base col＝0、4、…、60，共 1024 組 |
| 四埠一起輸出 | [輸出控制](../1151_hw3/01_RTL/core.v#L900) | 地址 base＋0／1／2／3，各送自己的結果；最後四筆 4092～4095 |

關鍵是 elaboration 時的 `generate for`：建立四份下列資料路徑，**不是軟體迴圈分四拍執行**。

```verilog
for (lane = 0; lane < 4; lane = lane + 1) begin : g_mac_lane
		localparam [5:0] LANE_OFFSET = lane;
		assign lane_product[lane] = multiply_pixel_weight(
				tile_mem[tile_mac_addr + LANE_OFFSET], tap_pixel_weight, mac_precision);
		// Each lane also owns product_reg, sum and result registers.
end
```

同拍四路 pixel 位於 `(tap_row, tap_col + lane)`，共用當拍 weight，但各加進自己的 `lane_sum[lane]`。相較前版新增三路算術資源；**仍只有一顆 image SRAM**，沒有複製四份影像。實際 cell 數與面積由合成決定，buffer 的 mux／走線也有成本。

| 已完成 | 尚未完成 |
| --- | --- |
| 組內像素重用、四路 MAC、四埠、六模式與 padding | 跨組保留 K−1 欄、每組只補 4K 個新位置 |
| 每組先載入再計算；沿用乘積與結果拆拍 | 雙 buffer、讀下一組與算本組重疊 |

Tile 以固定 8 欄 stride 儲存：K3／K4 未使用的洞不會被讀作有效資料。Reset 清空控制與四路狀態，不清除 SRAM／tile 內容；新一組所有有效位置重填後才設 `tile_ready`。

## 7. 本機實測與驗收界線

官方 testbench、patterns、watchdog 不變，以 `-DCYCLE=5.2` 跑 tb0～tb6，全部 `ALL DATA PASS`、`Total SPEC Error: 0`；有效案例各寫出 4096 筆。

| 測資 | 方案一 cycles | 本版 cycles | 降幅 |
| --- | ---: | ---: | ---: |
| tb1／tb2（各自） | 69640 | 38920 | 44.11% |
| tb3 | 98312 | 56328 | 42.70% |
| tb4 | 98320 | 56336 | 42.70% |
| tb5／tb6（各自） | 135176 | 77832 | 42.42% |
| 計分合計 tb1＋tb2＋tb3＋tb5 | 372768 | 212000 | **43.13%** |

同為 5.2 ns 時，計分時間 1.9383936 → **1.1024 ms，約 1.758 倍**。不是四倍：完整 tile 載入、管線 drain、rounding 與組間控制仍需時間。已取得本版合成 area、五條 MET 路徑及公開 gate tb0～tb6 結果截圖，gate cycles 與本機 RTL 一致；正式填報已更新，證據與限制見下一節。

現有 [integrated_reset_tb](../1151_hw3/local_tests/test_barcode_start.v#L2650) 已改為四路檢查，不新增另一份測試框架：

- 逐項獨立比對 tile 地址／padding／儲存值、四路 pixel／weight／last／product／sum，檢查 reader 與 MAC 發送 II=1。
- 六種模式切換，分別在 tile 讀取、部分 sum、組間交接、finalization、product、tile-ready 時非同步 reset；恢復後共 24576 筆 golden，四埠地址無重複／遺漏，DONE 閒置 20 拍。
- `STRESS_ARITHMETIC=1` 再跑相同六組：像素 254／255 保留 barcode LSB；最大正負及交替權重，W4 低 nibble 非零仍應忽略。另 24576 筆自算整數 golden 與中間 sum 全 PASS。
- 不改動的 reader 獨立測試仍 PASS：162 accepted、160 returned、2 reset-cancelled。RTL 另通過 Verilog-2005 elaboration。

重跑整合測試（在 RTL 目錄；stress 時加 `-P integrated_reset_tb.STRESS_ARITHMETIC=1`）：

```sh
iverilog -g2012 -s integrated_reset_tb -o /tmp/hw3_four_mac_reset.vvp \
	../local_tests/test_barcode_start.v core.v ../sram_4096x8/sram_4096x8.v
vvp /tmp/hw3_four_mac_reset.vvp
```

測試修正紀錄：舊單路 checker 的「4096 次 start、只有 port 1 有效、port 2 保留 W、SRAM 與 MAC 同時活躍」不再適用，已改為 1024 組／四埠與分階段檢查；這是架構假設更新，不是 RTL 算錯。本次上述驗證未遇到功能 FAIL；EDA lint、完整合成檢查與 gate timing 仍待確認。

## 8. ADFP 合成更新：面積增加，Area × Time 仍有收益

2026-11-10 使用者提供四路版 ADFP 結果截圖：`core_syn.timing` 列出的五條路徑皆為 `slack (MET) 0.00`，搜尋該報告無 `VIOLATED`；`Total cell area: 243288.658656`。

| 指標 | 方案一：單 MAC | 方案二：四路 MAC | 相對變化 |
| --- | ---: | ---: | --- |
| Total cell area (um^2) | 174355.547410 | 243288.658656 | 增加 68933.111246，約 39.54% |
| 計分 cycles（本機 RTL） | 372768 | 212000 | 減少 43.13% |
| 計分時間，假設皆 5.2 ns (ms) | 1.9383936 | 1.1024 | 約 1.758 倍加速 |
| Area × Time，假設皆通過 5.2 ns gate | 100% | 79.36% | **降低約 20.64%，待 gate 確認** |

這是以額外算術硬體及 buffer 換吞吐量，不是面積優化；不能由總面積截圖單獨拆算三路 MAC、FF buffer 與 mux 各占多少。先完成 gate，再決定是否繼續跨組重用／雙 buffer，避免只追求 cycles 而忽略新增面積。

截圖只證明所列路徑 MET，`0.00` 是報告顯示精度，不代表很大的 timing margin；沒有證明完整 lint／check_design／hold／SDF annotation／gate 均通過。合成 log 開頭可見同一 net 接到多個 B 腳位的訊息，需看完整訊息與 check_design 報告，不能單憑這一行判成多重驅動或直接改 RTL。

Lint 失敗與修正（2026-11-10）：SpyGlass 回報 `STX_VE_479`，在 core.v 第 395 行 generate 區塊內的 `localparam` 發生語法 fatal，`Design_Read`／`lint_rtl` 中止。原因是尚未啟用 Verilog-2005 解析；依工具明示建議，在 [lint.tcl](../1151_hw3/01_RTL/lint.tcl) 讀取 RTL 前加入 `set_option enableV05 yes`。只改 lint 設定，不改 RTL／合成約束；本機 Tcl 語法與順序檢查通過，ADFP SpyGlass 重跑結果仍待確認。當次「1 fatal、0 error、0 warning」不是 lint PASS，也不能由此宣稱沒有其他違規。

Gate 更新（2026-11-10）：使用者已補齊公開 tb0～tb6 的結果截圖，皆為 `ALL DATA PASS`、`Total SPEC Error: 0`；合法案例各有 4096 筆，tb1／tb2＝38920、tb3＝56328、tb4＝56336、tb5／tb6＝77832 cycles，與本機 RTL 一致。tb0、tb2～tb6 截圖可見 SDF 載入訊息；最後補交的 tb1 結果為 K3／W4，不能與 tb2 的 K3／W8 混用。圖中 SRAM warning 的 CLK 2600 ps＝2.6 ns；5.2 ns 下 reset 區間為 1.3～15.34 ns，該筆位於 reset 期間。截圖不能取代完整 log 的 SDF warning／reset 後 timing 檢查，也未驗證 hidden patterns。

先前建立的 report_v2.txt 比較草稿，已於公開 gate 案例結果補齊後依使用者要求刪除；[正式 report.txt](../1151_hw3/report.txt) 更新為四路版數據，保留使用者填寫的學號及 5.2 ns。面積取自本版合成，六案例 cycles 已由 gate 截圖逐一確認；不在正式報告加入草稿註解或比較表。

| 與原 report 比較 | 舊後端通過基準 | 目前四路版 |
| --- | ---: | ---: |
| Total cell area (um^2) | 178546.428143 | 243288.658656 |
| 計分 cycles | 1017496 | 212000（RTL／公開 gate 一致） |
| 同為 5.2 ns 的計分時間 (ms) | 5.2909792 | 1.1024 |
| Area × Time，舊基準＝100% | 100% | **28.39%，降低 71.61%** |

此表比較的是舊 report，不是上一表的方案一；兩者不可混稱。數據依已回報的 5.2 ns、合成面積與公開 gate cycles 計算，不等於實際加分比例或 hidden patterns 保證。使用者已選四路版更新正式報告；繳交時須同步該版 RTL、netlist／SDF、合成報告與正式 report，並保留完整 gate log，不可只替換報告數字。

## 原始疑問索引

保留反覆卡住的問題，答案已合併進上方圖解，不再重複整段敘述：

- 「四路是同一個 output，還是跨 output？」→ 第 1 節。
- 「p0 p1 p2 的縮排圖看不懂。」→ 第 2 節，改用實際座標與完整視窗。
- 「只共用 weight？像素在哪裡重用？是省讀 weight 嗎？」→ 第 3 節的 p2 路徑。
- 「為什麼只有 18？9 拍是什麼意思？」→ 第 2～4 節，區分數量、工作次數與時間。
- 「填空我都不會。」→ 共用 weight；各自保存 product／sum；tile buffer 供應四個 pixel。
- 「我們算 parallel 嗎？有複製硬體嗎？」→ 第 6 節，四份 `g_mac_lane` 才是算術平行，輸出埠只是傳送結果。