# 方案一：連續讀取＋單 MAC Pipeline

[回到優化總覽](optimize_Area_Timing_copilot_plan.md)

## 目標與範圍

保留一顆影像 SRAM、一組乘法器，提高單 MAC 的有效工作比例。原本單筆等待的非 padding tap 約每 4 cycles 才能啟動下一筆，目標是讓啟動間隔（initiation interval，II）朝 1 cycle 前進。

理想計算區段有接近四倍的改善空間，但整體仍包含管線填入／排空、掃描、點與點交接及時序限制。下方已有本機 RTL cycle 實測、伺服器合成面積截圖及使用者回報 slack 全 MET；gate 仍待驗證。不能把拆拍直接等同於提高 throughput。

## 連續讀取的是什麼？

**是同一個 output pixel 的各個 tap，不是同時計算多個 output。** 例如 K=3 時，一個 output 需要依序累加 9 組「來源像素 × 對應權重」：

```text
output(row, col)
    tap 0 → tap 1 → tap 2 → … → tap 8 → rounding → output
```

連續指每拍可接受下一筆 tap 請求，不表示 SRAM 地址全部連號。視窗跨列時地址會跳動；padding 提供 0，不必讀 SRAM，但仍需保留該 tap 的資料順序。

目前先讓同一個 output 內的 tap 重疊，整個 output 完成後才切換座標。跨 output 重疊是另一項控制設計，不包含在這一步。

## 分成哪些實作階段？

| 步驟 | 工作 | 目前狀態 |
| --- | --- | --- |
| A：乘法 stage | 乘積先存 `mac_product_reg`，下一拍才累加 | 已完成；最初單獨加入時仍逐筆等待 |
| B：連續 reader | 改成可連續接受 tap 的同步 SRAM 讀取管線 | 已實作；本機 II=1 檢查 PASS |
| C：資料與標記對齊 | 分開發送／完成索引，使 pixel、weight、valid、padding、last 對應同一筆 tap | 已實作；獨立逐項比對 PASS |
| D：整合驗證 | 確認 II、功能、reset、官方 cycle 限制，再做 synthesis／gate | 本機官方及 reset PASS；合成面積已取得、使用者回報 slack 全 MET；gate 待驗證 |

**「連續 reader 與資料標記對齊完成後」指 B＋C 整合完成，不是另一種 synthesis 階段，也不是又增加一個獨立優化方案。** B、C 先各自建立可測試的行為，再一起接回 MAC；不能只移除 `tap_pending` 就認為已完成。

## B：連續 Reader 在做什麼？

改動前的 reader 先服務完一筆，才接受下一筆：

```text
請求 tap 0 → SRAM → 像素 0 → 乘法 → 累加 0 → 才請求 tap 1
```

連續 reader 則允許多筆請求在不同管線位置同時前進。以下是填滿後的概念示意；此版本的精確 edge 時序另列於後面的實作紀錄：

| Cycle | Reader 回傳 | 乘法 stage | 累加 stage |
| --- | --- | --- | --- |
| T | pixel 2 | tap 1 | tap 0 |
| T+1 | pixel 3 | tap 2 | tap 1 |
| T+2 | pixel 4 | tap 3 | tap 2 |

單筆從請求到完成仍需數拍，但不再每筆都等整條管線清空。新 reader 的地址、CEN 與擷取時機必須符合同步 SRAM 模型及 gate 延遲；目前本機已驗證 II=1，gate timing 仍待驗證。

## C：什麼叫資料標記對齊？

假設地址產生端已發到 tap 5，但 reader 現在回傳的是 tap 2。如果仍拿「目前發送索引 5」選 weight，就會算成 `pixel_2 × weight_5`，數值錯誤。

正確方式是讓每筆資料帶著自己的標記：

| 欄位 | 用途 |
| --- | --- |
| `valid` | 這一級是否真的有一筆有效 tap |
| tap index 或已選出的 weight | 讓 pixel 使用自己的 weight，不讀取正在變動的全域發送索引 |
| padding | 這一筆應使用 0，而不是沿用舊 SRAM Q；像素已歸零後可不再攜帶此標記 |
| `last` | 這一筆是否為此 output 的最後一項，要隨最後一項的乘積到達累加端 |

例如 `pixel_2` 應與 `index=2`、對應的 `valid` 和 `last` 同時抵達乘法端；乘積暫存後，其 valid／last 也要跟著延遲。可以攜帶 index 再選 weight，或預先選好 weight 與 pixel 一起傳遞，不要求兩者都保存。

需要區分發送端索引與完成端進度：發送端在請求被接受時前進；完成端在有效乘積被累加時前進。送完最後一項不等於算完最後一項，必須等待管線排空與 rounding 後才結束 busy、更新 output 座標。

固定延遲且不會停頓的管線可用逐級 valid／tag 暫存器；若允許停頓，各級資料與標記必須一起停住，不能只移動其中一個。這不代表一定要增加複雜 FIFO。第一版維持 output 座標到結果完成，不必為尚未重疊的不同 output 額外攜帶座標標記。

## 第一步 A 實作紀錄（2026-11-10）

使用者加入 `mac_product_reg`、`mac_product_valid` 及乘積擷取 always block，累加輸入改讀暫存器。助理補齊兩個條件：MAC 等 `mac_product_valid` 才累加與更新索引；`tap_pending` 也等乘積被消費才清除，避免重複請求。

```text
目前：SRAM → 乘法 → product REG → 累加 → sum REG → rounding
```

當時只有拆拍，沒有各級重疊，每個 tap 反而多等一拍。面試上應分清 latency 與 throughput，不能將此中間版本稱為已完成的連續管線。以下保留該中間版本的失敗紀錄，不代表本節後方的最新結果。

### 官方本機回歸

使用 Icarus、CYCLE=5.2，未修改官方 watchdog：

| 測資 | 結果 | Execution Cycles |
| --- | --- | --- |
| tb0 | ALL DATA PASS，SPEC Error: 0 | 非法配置，不填報 |
| tb1／tb2 | 各 4096 筆，ALL DATA PASS，SPEC Error: 0 | 199184 |
| tb3 | 4096 筆，ALL DATA PASS，SPEC Error: 0 | 340008 |
| tb4 | 4096 筆，ALL DATA PASS，SPEC Error: 0 | 340016 |
| tb5／tb6 | FAIL：Runtime exceeded 500000 cycles | 超時，沒有官方完成拍數 |

### 為什麼 K=5 反而超時？

先前 K=5 每張 418384 cycles。加入 product REG 卻仍逐筆等待後，每個 tap 多一拍，而一張 K=5 有 4096 × 25 = 102400 個 tap，因此推算：

$$
418384 + 4096\times25 = 520784 > 500000
$$

520784 是依原基準推算，不是官方 TB 完成後量得的拍數。K=3、K=4 的 tap 較少，增加後仍未超限；這解釋了為何 tb0～tb4 通過而 tb5／tb6 timeout。不能靠放寬官方限制來視為通過；B＋C 才會消除逐筆等待的浪費。

### Reset 與資料檢查

既有 `integrated_reset_tb` 已改為觀察 product-valid 消費時機，新增獨立乘積比對、擷取乘積時 sum 保持／pending 不提前清除、product-valid reset 清除與 product-stage 中斷情境。

六種模式恢復後共 24576 筆完整 golden 輸出及每張完成後 20 拍閒置皆 PASS，模擬結束於 11032940.5 ns。這證明自製測試涵蓋的功能與恢復正確，不抵銷官方 tb5／tb6 超時。

## 下一步的驗收條件

- 先獨立驗證連續 reader：連續地址、地址跳動、valid 空拍、padding／非 padding 交錯、reset 清空有效標記。
- 接回 MAC 後逐項檢查 pixel／weight 配對、無重複或遺漏、last 隨最後一項累加、輸出完成前座標保持。
- 量測請求與消費間隔，證明各 stage 真正重疊，而不是只增加暫存器。
- 官方 tb0～tb6 在原 500000-cycle 限制內 PASS，重跑中途 reset／恢復，再進行 synthesis 與 gate。

## B＋C 連續讀取與對齊實作（2026-11-10）

已修改 [1151_hw3/01_RTL/core.v](../1151_hw3/01_RTL/core.v)。仍然只計算一個 output、一組 MAC，未實作四路 MAC 或跨 output 重疊。

### 真正的對齊設計在哪裡？

先前教學乘法範例假設 `reader_pixel` 與 `reader_weight` 已經配好，因此單看那段 always block 並不能解釋配對如何成立。不能靠放在同一個 always 或包成同一條訊號自動修正配錯。

本次實作是在請求被接受時，就選好 `weight_mem[mac_issue_index]`，保存進 `tap_read_weight`。它與 last 經過 `read → capture → pixel` 三組暫存器，對應 reader 相同的有效路徑；不是等 pixel 回來再拿已前進的發送索引選 weight。

以一筆非 padding tap 為例，表內暫存器值指該 edge 更新後的值：

| Edge | Pixel／Reader 路徑 | Weight／Last 路徑 |
| --- | --- | --- |
| E0 | 接受請求、存地址及 inside；`read_valid=1` | 存進 `tap_read_weight`／`tap_read_last` |
| E1 | SRAM 取樣已保存的地址；`capture_valid=1`，Q 在 edge 後更新 | 移到 `tap_capture_weight`／`tap_capture_last` |
| E2 | 擷取 E1 的 Q；padding 則填 0；`tap_pixel_valid=1` | 移到 `tap_pixel_weight`／`tap_pixel_last`，與 pixel 配好 |
| E3 | 乘法結果存進 `mac_product_reg`，`mac_product_valid=1` | 同時保存 `mac_product_last` |
| E4 | 累加 E3 保存的乘積 | 若該筆 last 有效，才設 finalize pending |

最後一項在 E4 累加後，E5 才由已保存的完整 sum rounding，E6 才由既有輸出控制發布結果。每個 edge 都可以同時處理不同 tap，例如 E2 擷取 tap 0 時，也正在接受 tap 2 的請求；表格只追蹤一筆，不能理解成一次只能走一列。

`valid` 路徑為 `read_valid → capture_valid → tap_pixel_valid → mac_product_valid`。Padding 不啟用 SRAM，但照樣經過相同延遲，不會插隊。資料／last 暫存器可保留無效舊值，只要 valid=0 就不得消費；reset 會清除各級 valid 與控制。

### 發送與完成如何分開？

- `mac_issue_index`：每次接受請求就增加，送滿 K^2 項即停止，kernel row／col 也在發送時前進。
- `mac_term_index`：改為已累加項目數，每次有效乘積累加才增加，最後會等於 K^2，而非停在 K^2−1。
- `tap_pending`：現在只是「發送數與完成數不同」的在途指示，不再用來禁止下一筆請求。
- `mac_product_last`：隨最後一項乘積抵達累加端，啟動 finalization；不是看正在前進的發送索引決定何時輸出。

### 本機官方回歸

Icarus、CYCLE=5.2，官方 TB 與 500000-cycle 限制未修改：

| 測資 | Execution Cycles | 結果 |
| --- | ---: | --- |
| tb0 | 不填報 | ALL DATA PASS，SPEC Error: 0 |
| tb1／tb2 | 各 69640 | 各 4096 筆，ALL DATA PASS，SPEC Error: 0 |
| tb3 | 98312 | 4096 筆，ALL DATA PASS，SPEC Error: 0 |
| tb4 | 98320 | 4096 筆，ALL DATA PASS，SPEC Error: 0 |
| tb5／tb6 | 各 135176 | 各 4096 筆，ALL DATA PASS，SPEC Error: 0 |

指定計分案例 tb1／tb2／tb3／tb5 合計 **372768 cycles**，舊通過版為 1017496 cycles；同為 5.2 ns 時，本機執行時間約為原本 36.64%，約 2.73 倍速度。後續合成面積與條件式 Area × Time 比較見「本次更動已證明與待驗證項目」，不能將 cycle 降幅直接當作最終分數改善比例。

### Cycles 改善完整比較

比較分成兩個基準，避免把中間版的退步誤認為原本架構的效能：

- **基準版**：已完成 rounding／finalization 優化、先前通過公開 gate 的 5.2 ns 版本，尚未加入 product REG 與連續 reader。
- **中間版**：只加入 product REG，但 reader 仍逐筆等待，tb5／tb6 在官方限制內無法完成。
- **本次版本**：product REG＋連續 reader＋weight／last 對齊；以下新 cycles 來自本機官方 TB 完整執行，不是理論估計。

計算定義：減少拍數＝舊 cycles−新 cycles；降幅＝減少拍數÷舊 cycles；加速比＝舊 cycles÷新 cycles。百分比取小數兩位，加速比取小數三位；「2.730 倍」表示同 period 下速度為原本的 2.730 倍，不是 cycles 減少 273%。

#### 相對先前通過後端的基準版

| 測資 | 模式 | 基準 cycles | 本次 cycles | 減少拍數 | 降幅 | 同 period 加速比 |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| tb1 | K3／W4 | 162320 | 69640 | 92680 | 57.10% | 2.331 倍 |
| tb2 | K3／W8 | 162320 | 69640 | 92680 | 57.10% | 2.331 倍 |
| tb3 | K4／W4 | 274472 | 98312 | 176160 | 64.18% | 2.792 倍 |
| tb4 | K4／W8 | 274480 | 98320 | 176160 | 64.18% | 2.792 倍 |
| tb5 | K5／W4 | 418384 | 135176 | 283208 | 67.69% | 3.095 倍 |
| tb6 | K5／W8 | 418384 | 135176 | 283208 | 67.69% | 3.095 倍 |

tb0 為非法配置檢查，不填報卷積執行拍數，也不計算加速比。tb4／tb6 仍需功能通過，但不加入作業指定的四案例計分時間。

#### 相對只有 Product REG 的中間版

| 測資 | 中間版 cycles | 本次 cycles | 減少拍數 | 降幅 | 同 period 加速比 |
| --- | ---: | ---: | ---: | ---: | ---: |
| tb1／tb2（各自） | 199184 | 69640 | 129544 | 65.04% | 2.860 倍 |
| tb3 | 340008 | 98312 | 241696 | 71.09% | 3.458 倍 |
| tb4 | 340016 | 98320 | 241696 | 71.08% | 3.458 倍 |
| tb5／tb6（各自） | 超過 500000，未完成 | 135176 | 不計實測差值 | 不計 | 不計 |

先前推算中間版 K5 約需 520784 cycles，不是官方完成後量得的結果，因此不將它放入實測改善表，也不計算中間版的四案例完整總和。本次 K5 已在原 watchdog 內完成並 PASS，不只是取得較低的估計值。

#### 指定四案例與執行時間

| 比較項目 | 基準版 | 本次版本 | 改善 |
| --- | ---: | ---: | --- |
| tb1＋tb2＋tb3＋tb5 合計 cycles | 1017496 | 372768 | 減少 644728，降幅 63.36% |
| 合計執行時間，均以 5.2 ns 換算 | 5.2909792 ms | 1.9383936 ms | 減少 3.3525856 ms，速度 2.730 倍 |

此執行時間依官方 Execution Cycles 換算，不含影像載入，也不是整段模擬的 wall-clock 時間。新時間為基準的 36.64%。若後續 synthesis／gate 必須改用不同 period，應用各版本自己的 period 重新比較執行時間，不能直接拿 cycle 加速比代替時間加速比。

主要收益是取消每個 tap 的逐筆等待，讓 SRAM、乘法與累加重疊，而不是增加乘法器或啟用更多輸出埠。tap 數較多的 K5 能攤薄每個 output 固定的開始／排空／輸出成本，因此整體收益比 K3 更大；II 從約 4 朝 1 改善，不表示完整案例必然四倍加速。

**此表本身只證明本機 cycles／同 period 執行時間改善。** 後續已取得新合成面積及 slack 全 MET 的使用者回報，整理如下；仍不能以舊面積乘新 cycles，也不能省略新 netlist／SDF 的 gate 驗證。

## 本次更動已證明與待驗證項目

### 證據來源與合成結果（2026-11-10）

本機 Icarus 官方回歸及自製 reader／reset 測試提供前述功能與 cycle 證據。使用者在伺服器執行 synthesis 後提供 Design Compiler Y-2026.03 的 area 報告截圖（04:42:49），並回報「slack 都 MET」。以下面積直接取自截圖；未取得完整 timing／lint／gate log，不將回報延伸成所有 timing checks 已審查通過。

| 項目 | 先前通過後端的基準版 | 本次連續讀取版 | 結論 |
| --- | ---: | ---: | --- |
| Total cell area | 178546.428143 um^2 | 174355.547410 um^2 | 減少 4190.880733 um^2，降幅 2.35% |
| 計分四案例合計 cycles | 1017496 | 372768 | 減少 644728 cycles，降幅 63.36% |
| 合計執行時間，均以 5.2 ns 換算 | 5.2909792 ms | 1.9383936 ms | 同 period 速度約 2.73 倍 |
| 合成 slack | 先前報告 MET | 使用者回報全 MET | 本次完整 timing 報告尚未提供 |
| 公開 gate tb0～tb6 | 先前版本 PASS | 尚未提供本次結果 | 不能沿用舊 netlist 的通過結論 |

本次截圖另列 Macro/Black Box area＝131906.968750 um^2、Net Interconnect area＝378328.608185、Total area＝552684.155595。作業比較使用 **Total cell area＝174355.547410**，不是包含估計連線面積的 Total area；SRAM macro 已包含在 Total cell area，不可再加一次。

### 這次實際證明了什麼？

1. **既有單埠 SRAM 與單 MAC 可以透過重疊工作減少等待。** 本機已驗證 tap II=1、pixel／weight／last 配對、六模式 golden 與 reset 恢復；不是只增加 register 而沒有吞吐量收益。
2. **這次新增管線暫存器沒有讓合成總面積變大，實測反而下降 2.35%。** 因此「新增 reg 必定增加整個設計面積」不成立；但仍不能證明單一 FSM、MUX 或某組 reg 分別貢獻多少，需受控實驗及細部報告才能歸因。
3. **使用者回報本次合成 slack 全 MET。** 這支持本次合成設定下的時序結果，但不代表最高頻率提高、任意 period／PVT 都通過，也不能單憑 area 截圖宣稱 hold 或 gate timing 已通過。
4. **若本次伺服器仍使用 5.2 ns，綜合新面積與本機 cycles，Area × Time 比較約降低 64.22%。** 這是合成面積＋RTL cycles 的比較，仍需新 gate 結果確認，不能稱為已完成最終驗收或已取得分數。

同 period 的計算為：

$$
\frac{(Area\times Time)_{new}}{(Area\times Time)_{old}}
=\frac{174355.547410}{178546.428143}
	imes\frac{372768}{1017496}
\approx0.357759
$$

也就是新值約為舊值的 35.78%，降幅約 64.22%。合成面積降幅與 cycle 降幅應相乘比較，不能直接相加。若本次 period 不是 5.2 ns，需再乘新舊 period 比後重算。

### 尚未證明與下一步

本次尚未提供 gate tb0～tb6、新 netlist／SDF timing-check log，以及完整 timing／lint 報告。下一步用此次合成產生的檔案跑 gate，核對輸出、cycles、finish 與 reset 以外的 timing warnings，並確認實際使用的 clock period。完成後才更新 [1151_hw3/report.txt](../1151_hw3/report.txt) 的繳交數據；目前保留舊版報告，不以部分新數字混填。

## 設計釐清：對齊、FSM、MUX 與面積

### Non-blocking 不是自動對齊

原始疑問：「多加 `tap_capture_weight`、`tap_pixel_weight`，改成 non-blocking，因為有一拍延遲就對齊了？」

不是。先分析 pixel 路徑的實際延遲，再刻意配置 weight 路徑的暫存級數。`<=` 讓每個暫存器取得上升沿前的右側值，只負責實作逐級保存，不會自動判斷需要幾級。

```verilog
tap_read_weight <= weight_mem[mac_issue_index];
tap_capture_weight <= tap_read_weight;
tap_pixel_weight <= tap_capture_weight;
```

本設計 E0 接受請求、存地址與 weight，E1 SRAM 讀取且 weight 移到 capture，E2 擷取 pixel 且 weight 移到 pixel，兩者才配好；E3 保存乘積。少一級或多一級都可能配到相鄰 tap。資料與標記不必包成同一條訊號，重點是代表同一筆 tap、延遲相符，且停頓／reset 規則一致；本版固定延遲、沒有下游 backpressure，以 valid 區分有效資料與空拍。

### 移除的是逐筆等待 FSM，不是所有控制

原始疑問：「移除 reader 原本逐筆等待的狀態控制，是什麼意思？」

舊 reader 使用 `IDLE → READ → CAPTURE → IDLE`，只有 IDLE 才 ready，READ／CAPTURE 期間拒絕下一筆。新版取消這個單筆服務 FSM，以 `read_valid → capture_valid → o_pixel_valid` 記錄各階段是否有資料；解除 reset 後 reader 每拍 ready。

| Edge | 接受請求 | SRAM 讀取 | 擷取 Q |
| --- | --- | --- | --- |
| E0 | tap 0 | 無 | 無 |
| E1 | tap 1 | tap 0 | 無 |
| E2 | tap 2 | tap 1 | tap 0 |
| E3 | tap 3 | tap 2 | tap 1 |

地址保存、讀取與擷取工作仍然存在，只是不再互斥。核心也取消用 `!tap_pending` 阻擋下一個 tap，才使整條管線連續。Output-point 控制、valid、padding、last 與 finalization 並未移除。

### FSM 不等於 MUX，也不是 MUX 換 Reg

原始疑問：「原本有 MUX 改成 reg，未必面積變大，可能更小？」以及「FSM 本身不是 MUX 嗎？」

FSM 是有狀態的控制電路，包含狀態暫存器（FF）、下一狀態組合邏輯、輸出控制邏輯。組合邏輯可能含 MUX、狀態解碼與邏輯閘；`case (state)` 不保證直接合成為一顆 MUX，`state == IDLE` 也可能只是比較／解碼。

MUX 負責選擇，reg 負責保存，不能互相直接替代。本次是「狀態 FF＋逐筆狀態轉移／解碼」改成「管線 FF＋逐級 valid 控制」。MUX 不一定消失，例如條件式更新地址需要保留舊值，可能合成為帶 enable 的 FF，或 MUX＋FF。

### 面積成本與 Area × Time

原始疑問：「持續增加 reg，是否一直擴大面積？Timing 提升是否遠大於面積成本？」

合成前的判斷（保留）：新增 weight／last／product 暫存器有儲存與 clock／reset 負載成本；部分 FSM／解碼可能簡化，工具也會重新最佳化，所以總面積可能增加或減少。移除 FSM 不保證抵銷新增 reg，沒有新 synthesis 報告就不能宣稱省面積。

本次未複製整張影像 SRAM，也沒有增加多路乘法器，重點是用少量管線儲存提高既有資源利用率。合成後更新：cycles 減少 63.36%、同 period 速度約 2.73 倍，加上新總面積下降 2.35%；最高頻率提升與最終 gate 驗收仍未證明。

定義新舊面積比為 r_A、clock period 比為 r_P：

$$
\frac{(Area\times Time)_{new}}{(Area\times Time)_{old}}
=r_A\times r_P\times\frac{372768}{1017496}
\approx r_A\times r_P\times0.3664
$$

比值小於 1 才表示改善。若新版本也通過 5.2 ns，則 r_P＝1，新面積低於舊版約 2.73 倍時仍有收益；這是損益平衡條件，不是面積成長預測。Period 改變時必須重新代入。

### Pipelining、Parallelism 與 Retiming

本次最精確的名稱是 pipelining；不同階段同時處理不同 tap，可稱 pipeline parallelism，但不是複製四路 MAC 的資料平行，也不是每拍產生一個 output。每個 output 仍需 K^2 項累加，完成後才換座標。

嚴格的 retiming 指重新安排既有暫存器在組合邏輯間的邊界；本次新增管線狀態並重設發送／完成控制，不宜只稱為 retiming。

### 新版本仍可能發生 Slack Violation

原始疑問：「本次改動不可能反而造成 slack violation，對嗎？」

**不對，新增管線與功能回歸通過，都不能保證時序通過。** 切開乘法與累加，預期可縮短該段組合路徑，但最差路徑可能換到別處；先前 5.2 ns 的通過結論只適用當時的 netlist，不適用重新修改的 RTL。

- Setup：發送索引到 weight 選擇／暫存、tap 座標到來源地址暫存、SRAM Q 到 pixel 暫存、sum 加法與控制等路徑，仍各自需要滿足約束。這些是需檢查的路徑，不是已量得的新 critical path。
- 新增暫存器與改寫控制可能改變 fanout、clock／reset 負載、cell 選擇及 buffer，工具重新 mapping 後不保證每條路徑都變短。
- Hold：短路徑與 SRAM 地址／CEN 等介面的 hold 也需檢查，不能只看最大延遲的 setup 報告。調長 period 也不必然解決 hold。
- 本機 Icarus 功能與 cycle 測試不能當成實體 timing signoff；II=1 是每拍可接受一筆，不代表那一拍必然能壓到 5.2 ns。

當時要求重新 synthesis／STA，而不是假設舊版時序結論可沿用。後續使用者已回報新合成 slack 全 MET 並提供新面積；仍需核對完整 timing／lint 報告、實際 period，並用新 netlist／SDF 跑 gate。這次的 MET 回報不改變「加入管線本身不保證時序收斂」的原則。

合成前面試可說「已證明減少等待與提高 throughput，後端數據尚待確認」；合成後可更新為「本次總面積下降 2.35%，合成 slack 回報全 MET，gate 待驗證」。兩個階段都不能說「加入管線就保證不會 slack violation」。

## 面試 Note

> 原本 SRAM reader 與 MAC 採逐筆等待，硬體有很多空拍。我改成固定延遲的串流管線，分離請求發送與累加完成進度，讓 SRAM、乘法與累加重疊工作，達成 tap initiation interval＝1 cycle。
>
> 難點是同步 SRAM 的回應時序，以及 pixel、weight、valid、padding、last 的對齊；最後一項必須真正累加完成，才能輸出及切換座標。
>
> 六模式功能與 reset 回歸通過，計分案例 cycles 減少 63.36%；新面積與後端 timing 仍待驗證。

以上保留合成前的原始面試說法。**合成後補充版本：**

> 本次連續 SRAM read 與 MAC 管線化使計分案例 cycles 減少 63.36%，合成 Total cell area 由 178546.428143 降至 174355.547410 um^2，約減少 2.35%；合成 slack 回報全 MET。若沿用 5.2 ns，Area × Time 比較約改善 64.22%，目前仍待新 netlist／SDF 的 gate 驗證。面積下降是整體合成結果，不能單獨歸因為移除 FSM。

### Reader 與整合 Reset 回歸

[1151_hw3/local_tests/test_barcode_start.v](../1151_hw3/local_tests/test_barcode_start.v) 內新增 `streaming_reader_tb`，直接接原 SRAM 模型，檢查固定延遲、連續請求、地址跳動、valid 空拍、padding 交錯、CEN／WEN 與 reset 取消。162 筆接受、160 筆正確回傳、2 筆 reset 取消，PASS。

更新既有 `integrated_reset_tb`，不依 RTL 自己回傳的索引建立預期值，而是以獨立發送／像素／完成計數推導來源位置、weight、product、last 與完整 sum。六模式恢復後共 24576 筆 golden、每張 20 拍 DONE 閒置 PASS；觀察到 311363 個請求／pixel／product 同時有效的 cycle，逐點請求 II=1。結束於 3463100.5 ns。

Reset 中斷包含多級同時有資料、部分累加、點與點交接、finalization、product stage；確認舊交易不會流入重新載入的影像，reset 不會清空 SRAM。

### 本輪測試修正紀錄

1. 更新整合檢查器後，起初沿用上一個 output 的 sum，於 46212.75 ns 誤報；修正新 output 開始時預期 sum 歸零後，同一測試 PASS，未因此改 RTL。
2. 獨立 reader 測試起初誤接提供模型不存在的 `EMA` 埠，elaboration 失敗；移除該測試埠後繼續驗證。
3. 獨立測試第一個 clock 前尚未施加 reset，於 2.6 ns 偵測到未初始化控制；補上啟動 reset 後，同一測試 PASS。

執行方式（從 `1151_hw3/01_RTL`）：

```sh
iverilog -g2012 -Wall -s streaming_reader_tb -o /tmp/hw3_stream_reader.vvp ../local_tests/test_barcode_start.v core.v ../sram_4096x8/sram_4096x8.v
vvp /tmp/hw3_stream_reader.vvp
iverilog -g2012 -Wall -s integrated_reset_tb -o /tmp/hw3_stream_reset.vvp ../local_tests/test_barcode_start.v core.v ../sram_4096x8/sram_4096x8.v
vvp /tmp/hw3_stream_reset.vvp
```

檔內較早的 isolated MAC／single-outstanding wrapper 保留原架構的內部訊號假設，不列入本次連續版本的通過宣告；若要重新使用，必須先更新其握手／索引斷言。

目前本機功能與官方 cycle 限制通過；本機編譯僅見 inherited-timescale 警告。伺服器 synthesis 面積已取得，使用者回報 slack 全 MET；尚未提供本次完整 lint／timing／gate 結果。[1151_hw3/report.txt](../1151_hw3/report.txt) 保留先前後端通過版數值，待新版本 gate 等必要檢查完成後再更新。