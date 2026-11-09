Updated todo list

可以，先不改檔案。我會對照目前 MAC 的乘法、累加與結果處理，找出哪裡適合拆拍，以及拆拍後對握手和 cycle 數的影響。


Read , lines 115 to 169

Read , lines 200 to 415

有，而且目前有明確的修改方向。**我會優先考慮簡化 round/clamp，或把最後的結果處理獨立成一拍，不急著把整個 MAC 重寫。** 這裡先討論，不改檔案。

**目前為什麼太長**
對照 `core.v:320`，最後一個 tap 現在同一拍完成：

```text
索引選權重 → 解碼權重 → 乘法 → 累加 → round/clamp → mac_result
```

關鍵是：

```verilog
mac_sum <= mac_next_sum;
mac_result <= round_and_clamp(mac_next_sum);
```

這兩行**不是先存 sum、下一拍才處理結果**。兩個暫存器同拍更新，右側組合邏輯必須在那一拍內全部算完。`function` 也不會自動增加 pipeline。

**方案一：簡化 Round/Clamp**
目前 `core.v:129` 的描述是：

```text
取絕對值 → 加 64 → 右移 → 恢復正負號 → clamp
```

但輸出限定在 `[0,255]`：

- **負的累加值，最後一定輸出 0**，不需要先算絕對值與負數 rounding。
- 非負值只需判斷飽和，再做 rounding。
- 除以 128 可由固定的 bit 選取實作，rounding 由被捨棄部分判斷是否進位。

這能讓 RTL 更直接地描述所需電路。**不增加 cycle，也不改握手**；但 DC 可能已做部分最佳化，實際改善要重新合成確認。

## 方案一實作與結果（2026-11-10）

以上為修改前的討論；以下記錄方案一完成後的 RTL 與伺服器合成結果。結果依據使用者提供的 timing report 截圖，不代表其他驗證已完成。

### 實作內容

只替換 `round_and_clamp`，保留原本 MAC、tap request 與輸出控制：

```verilog
function [7:0] round_and_clamp;
	input signed [20:0] sum;

	begin
		if (sum[20])
			round_and_clamp = 8'd0;
		else if (sum[19:7] >= 13'd255)
			round_and_clamp = 8'd255;
		else
			round_and_clamp =
				sum[14:7] + {7'b0, sum[6]};
	end
endfunction
```

- `sum[20]`：符號位，負數最終一定被 clamp 成 0，因此直接輸出 0。
- `sum[19:7]`：非負累加值除以 128 的整數部分；已達 255 時直接飽和。
- 其餘情況的整數部分最多為 254，可用 `sum[14:7]` 加上進位值，不會超過 255。
- `sum[6]`：餘數是否至少為 64，決定非負數 rounding 是否加 1；串接為 8 bits 以明確匹配加法寬度。

固定右移本來通常就會合成成接線；這次並不是移除一般除法器，而是希望簡化絕對值、符號恢復與結果選擇等邏輯。

### 合成結果比較

| 項目 | 修改前 | 方案一完成後 |
| --- | --- | --- |
| Clock period | 5.0 ns | 5.0 ns |
| 最差 slack | 約 −0.55 ns | 約 −0.43 ns |
| 最差路徑起點 | `mac_term_index_reg[1]` | `mac_term_index_reg[2]` |
| 最差路徑終點 | `mac_result_reg`，多個 bit | `mac_result_reg[7]`，其他接近路徑亦到結果暫存器 |
| Timing 是否通過 | 否 | **仍未通過** |
| Total cell area | 約 184295.52 um^2 | 尚未提供新 area 報告，無法比較 |
| 新增 pipeline 階段／cycle | 無 | 無；RTL 控制未變，預期 clock count 不變，待功能測試確認 |

最差 slack 改善約 **0.12 ns**，但仍有約 **0.43 ns** 的 setup violation。這是不同版本各自最差路徑的比較，不代表同一條實體路徑縮短 0.12 ns，也不能直接換算成整體速度提升百分比。

### 修改後的路徑證據

截圖中的接近最差路徑，可看到以下中間節點：

```text
mac_term_index_reg[2]
	↓ 權重選擇與解碼相關邏輯
乘法器 B[7]
	↓
乘法器 product[15]        累積 arrival time 約 4.09 ns
	↓
累加器 SUM[20]            累積 arrival time 約 5.14 ns
	↓ 後續結果處理／選擇邏輯
mac_result 暫存器         累積 arrival time 約 5.7 ns
```

這些時間是各節點的**累積 arrival time**，包含報告中的 launch clock delay 等項目，不是各段單獨的延遲，也不能直接當作最小可用 clock period。它們支持這條路徑確實經過乘法、累加與後續結果處理，而非只由起點、終點名稱猜測。

### 結論與待驗證項目

**方案一有改善，但不足以通過 5 ns timing；尚不能判斷面積或作業效能分數是否改善。**

本次修改的 rounding 等價測試、RTL simulation、lint 與 gate simulation 結果尚未在目前提供的資料中確認。後續先驗證功能，再嘗試方案二將結果處理獨立成一拍；是否通過 5 ns、增加多少面積及執行時間，仍需重新量測，不能由目前 slack 保證。

**方案二：最後結果多一拍**
把流程拆成：

```text
最後一個 tap：
權重選擇 → 乘法 → 累加 → 存入 mac_sum

下一拍：
mac_sum → round/clamp → 存入 mac_result、拉高 result_valid
```

中間的 `mac_sum` 真正把長路徑隔開。

- 每個輸出點多 **1 cycle**，整張影像多約 **4096 cycles**。
- 相對目前 tb1 的 158224 cycles，約增加 **2.6%**。
- 如果換來足夠的週期縮短，總時間仍可能改善。
- 必須在結果處理期間阻止新的 tap request，並維持座標、busy 與 result_valid 的對齊。

這是**直接針對目前 critical path、修改範圍相對小**的方案。不過乘法加累加那段仍可能成為新的最差路徑。

## 方案二實作、驗證與週期調整歷程（2026-11-10）

以下為方案二完成後的紀錄，補充前面的原始提案與當時尚未確認的驗證狀態。保留方案一的 rounding 簡化，另外將最後結果處理拆到下一拍。

### 實際修改與分類

- 新增 1-bit 控制旗標 `mac_finalize_pending`，reset 時清為 0。
- 最後一項到來時，仍執行 `mac_sum <= mac_next_sum`，但只將旗標設為 1，不立即產生結果，`mac_busy` 維持 1。
- 下一拍讀取已包含最後一項的 `mac_sum`，執行 rounding，更新 `mac_result`、拉高 `mac_result_valid`，並清除 busy 與旗標。
- 結果處理期間以 `!mac_finalize_pending` 阻止新 tap request；POINT 與輸出邏輯保持原本的結果握手方式。

沒有新增另一組累加資料暫存器，而是利用既有的 21-bit `mac_sum`，讓 rounding 不再繞過它。

```text
修改前：乘法 → 累加 ─┬→ mac_sum REG
					└→ rounding/clamp → mac_result REG

修改後：乘法 → 累加 → mac_sum REG → rounding/clamp → mac_result REG
					第一階段          下一拍的第二階段
```

較精確的名稱是「結果處理拆拍」或「增加結果處理階段」，不是典型 retiming：沒有搬動既有暫存器，而是改變控制與資料使用時機，使每個輸出晚一拍。目前也沒有讓不同輸出點重疊運算，不能因此宣稱吞吐量提高。

### 本機功能驗證結果

使用 Icarus Verilog，並非伺服器 VCS 或 gate/SDF 驗證：

| 測試 | 結果 |
| --- | --- |
| 官方 tb0～tb6 | 全部 ALL DATA PASS，Total SPEC Error: 0；合法案例各 4096 筆結果 |
| 完整 rounding 輸入範圍 | 全部 2,097,152 個 signed 21-bit 輸入通過，另含定向邊界案例 |
| 六組跨模式 reset／恢復 | 共 24,576 筆恢復後 golden 輸出通過，每張完成後 20 拍保持閒置 |
| Reset 中斷位置 | SRAM READ 等待、MAC 部分累加、兩點交接、新增的 finalization 階段 |
| 完成階段檢查 | 最後一項不能立即送出結果；下一拍才完成；期間 busy 保持且不發出新 tap request |
| 檔案診斷與 whitespace 檢查 | 通過；不等於伺服器 SpyGlass lint 通過 |

| 模式 | 拆拍前 Execution Cycles | 方案二 Execution Cycles | 差異 |
| --- | --- | --- | --- |
| tb1／tb2 | 158224 | 162320 | +4096 |
| tb3 | 270376 | 274472 | +4096 |
| tb4 | 270384 | 274480 | +4096 |
| tb5／tb6 | 414288 | 418384 | +4096 |

因此每個輸出增加 1 cycle 已由完整影像測試確認，不只是推估。這些是 RTL TB 計數，不代表後端效能或 gate 已通過。

### 伺服器合成歷程

依據使用者提供的 DC 報告截圖：

| 版本 | Clock Period | 最差報告 Slack | 主要路徑與結果 |
| --- | --- | --- | --- |
| 原始結果處理 | 5.0 ns | 約 −0.55 ns | 終點為 `mac_result_reg`，VIOLATED |
| 方案一 | 5.0 ns | 約 −0.43 ns | 仍到 `mac_result_reg`，VIOLATED |
| 方案一＋二 | 5.0 ns | 約 −0.05 ns | `mac_term_index_reg[2]` → `mac_sum_reg[19]`，VIOLATED |
| 方案一＋二 | 5.1 ns | 約 −0.06 ns | `mac_term_index_reg[0]` → `mac_sum_reg[17]` 等；另有 reset 輸入到權重暫存器的違反 |
| 方案一＋二 | 5.2 ns | 顯示 0.00 ns，MET | 五條最差 max-delay 報告路徑皆 MET，搜尋 VIOLATED 無輸出 |

5.0 ns 時，方案二相較方案一改善約 0.38 ns，且 critical path 終點由結果暫存器移到累加暫存器，支持拆拍已生效；瓶頸轉為權重選擇、乘法與累加。

### 為什麼加 0.1 ns 沒有保證改善？

原本的疑問是：「週期增加 0.1 ns，不是每條路徑就直接多出 0.1 ns 嗎？」

這只適用於固定電路，且時序預算隨週期等量增加的路徑。重新執行 `compile` 會讓 DC 根據新約束重新選擇 cell、buffer 與邏輯實作，因此電路延遲也可能改變；工具嘗試滿足目標，但不保證成功或 slack 隨週期單調改善。

| 各版本的最差路徑 | Arrival Time | Required Time | Slack |
| --- | --- | --- | --- |
| 5.0 ns 合成 | 約 5.32 ns | 約 5.26 ns | 報告約 −0.05 ns |
| 5.1 ns 合成 | 約 5.40 ns | 約 5.34 ns | 報告約 −0.06 ns |

預算增加約 0.08 ns，但新的最差路徑也慢了約 0.08 ns，抵消改善。這是不同版本各自最差路徑的比較，不能當成同一條路徑的逐項延遲差；表格數字有顯示精度誤差。沒有完整 netlist／area 比較，不能斷言工具是為了省面積而變慢。

此外，本作業 I/O delay 設為 `cycle * 0.5`，也會隨週期改變，因此不是所有路徑都完整增加 0.1 ns 預算。

TA Q29 明確允許 0.01 ns 的調整刻度；先試 5.1 ns 是工程上的試點，不是規定必須每次增加 0.1 ns，也不能由 Q29 推論 0.01 ns 是絕對最小刻度。

### 面積結果與原因判讀

後續使用者提供 5.2 ns 合成的 area 報告截圖，確認新版 Total cell area 為 **178546.428143 um^2**，包含 SRAM macro。

| 版本 | Clock Period | Total Cell Area |
| --- | --- | --- |
| 原始版本，setup 未通過 | 5.0 ns | 184295.521912 um^2 |
| 方案一＋二，setup 報告 MET | 5.2 ns | 178546.428143 um^2 |
| 差異 | 不同週期與 RTL 的整體比較 | 減少 5749.093769 um^2，約 3.12% |

**疑問：面積變小是純粹巧合，並非預期效果嗎？**

不是無原因的隨機巧合，而是 RTL 與約束改變後，DC 最佳化及技術映射產生的結果；但面積下降不是方案二能事先保證的效果。

- 方案一簡化 rounding 描述，可能減少所需的算術與選擇邏輯；DC 原本也可能已完成部分等效簡化，所以不能僅看 RTL 判定減少多少面積。
- 方案二的主要目標是切短單拍組合路徑。它新增 1-bit 控制旗標，但重用既有 `mac_sum` 資料暫存器；不能套用「新增整組 pipeline registers，所以面積必定增加」的推論。
- 拆拍與週期調整會改變 timing 壓力，DC 可能改用不同大小的 cell、buffer 或邏輯結構，使總面積增加或減少。此處只是可能機制，不是已確認的減少原因。

目前同時改了 rounding、結果處理時序與 clock period，且缺少中間版本的 area／cell 組成比較，因此不能將 3.12% 的下降單獨歸因於其中一項。若要分離原因，應固定相同 period 與其他合成條件，逐版比較 Total cell area、組合／循序面積及 buffer 等元件組成。

精確結論是：**面積下降是實測到的有利結果，但不是拆拍必然帶來的收益，目前也尚未確認各項修改的貢獻。** 作業效能仍看 Area × Time；新版多了執行 cycles、使用 5.2 ns，而原始 5.0 ns 版本 setup 未通過，不能只由面積減少 3.12% 就推論分數提高。

### 5.2 ns 通過的範圍與後續工作

目前可確認的是最差五條 setup/max-delay 報告路徑皆為 `MET 0.00`；不代表所有時序類型與功能驗證已完成，且餘裕很小。

合成 log 未見截圖所列的 `Error:`，但包含 unreachable default、empty always block、netlist assign/tran 與 unloaded／undriven nets 警告。`SYNOPSYS_UNCONNECTED_1/2` 同時沒有 driver 與 load，看起來是未連接的佔位線路；不能只由警告名稱斷言功能錯誤，也不能因此宣稱所有警告皆可忽略。

新版 Total cell area 已由上述截圖確認；當時尚缺完整 `check_timing` 內容、新版伺服器 lint 與 gate simulation 結果。後續公開 gate 測試已執行，結果見下節；完整 `check_timing` 內容、新版伺服器 lint 與完整 gate log 審查仍待確認。應保留這次 5.2 ns 版本的 RTL、SDC、netlist、SDF 與報告。面積分數仍應比較包含 SRAM 的 Total cell area，不能由 slack 推論分數。

### 伺服器 Gate Simulation 指令與結果

在已執行 `cb` 載入工具環境的 tcsh 終端機中，使用同次 5.2 ns 合成所產生的 netlist 與 SDF。現有 gate file list 的 SRAM 模型皆被註解，因此本指令直接額外加入 4096×8 SRAM 模型，不修改 file list。

```tcsh
cd "$HOME/Desktop/HW3_phase06/1151_hw3/03_GATE"
mkdir -p logs
vcs -f rtl_03.f ../sram_4096x8/sram_4096x8.v -full64 -R -debug_access+all +v2k -sverilog -top testbed +maxdelays -negdelay +neg_tchk +define+SDF+tb0 +define+CYCLE=5.2 -o simv_tb0 |& tee logs/gate_tb0.log
```

`+define+SDF+tb0` 同時定義 SDF 與 tb0，TB 會回標 `../02_SYN/Netlist/core_syn.sdf` 到 `u_core`。不可加 `+notimingcheck` 來掩蓋 gate timing 問題。

tb0 只驗證非法配置流程；將指令中的 `tb0`、`simv_tb0` 與 log 名稱換成 tb1～tb6 即可逐一執行。檢查 SDF 是否成功載入、ALL DATA PASS、Total SPEC Error: 0，以及 reset 解除後是否有 timing violation；不能只以程序 exit code 判斷成功。

後續使用者已在伺服器執行 tb0～tb6，並逐一提供 VCS 結果截圖；不是由助理在本機執行。所有截圖顯示 SDF annotation 完成、ALL DATA PASS 與 Total SPEC Error: 0。

| 測資 | 模式 | 結果筆數 | Gate Execution Cycles | 功能結果 |
| --- | --- | --- | --- | --- |
| tb0 | 非法配置 K=0、W0 | 不執行卷積 | 不填報 | PASS |
| tb1 | K=3、W4 | 4096 | 162320 | PASS |
| tb2 | K=3、W8 | 4096 | 162320 | PASS |
| tb3 | K=4、W4 | 4096 | 274472 | PASS |
| tb4 | K=4、W8 | 4096 | 274480 | PASS |
| tb5 | K=5、W4 | 4096 | 418384 | PASS |
| tb6 | K=5、W8 | 4096 | 418384 | PASS |

各截圖均出現 SRAM CEN 的 `$setuphold` violation，事件為 `posedge CLK:2600`、`posedge CEN:2374`，單位為 ps；檢查事件發生在 2.6 ns。依官方 TB 的 `CYCLE=5.2`、`RST_DELAY=2` 排程，外部 reset 於 1.30 ns 拉低、15.34 ns 解除，因此這筆屬於 TA 允許的 reset 有效期間。截圖中未見解除 reset 後的 violation，但仍應保存並逐行審查完整 log，不能將功能 PASS 等同於所有 timing 檢查均通過，也不代表隱藏測資已驗證。

### 填報與本次優化摘要

`report.txt` 已依上述伺服器 gate 拍數填入六組 Execution Cycles，Clock Period 填 5.2 ns，Area 填包含 SRAM 的 Total cell area 178546.428143 um^2。學號未提供，保留原欄位空白，繳交前須補齊。

本次變更包含：簡化 rounding／clamp、利用既有 `mac_sum` 將結果處理拆到下一拍、新增 finalization 控制旗標並阻擋該階段的 tap request、擴充既有 reset／恢復測試，以及將合成週期調整為 5.2 ns。結果為五條最差 setup 報告路徑 MET、面積較原始版本減少約 3.12%、各合法影像增加 4096 cycles，公開 gate tb0～tb6 功能皆 PASS。沒有新增多組 MAC，也未實作方案三的乘積暫存器；此變更不是純 retiming。

**方案三：乘法後加 Pipeline**
進一步拆成：

```text
選權重 → 乘法 → product_reg
product_reg → 累加 → mac_sum
mac_sum → round/clamp → mac_result
```

能拆得更短，但要同步保存 `product_valid`、最後一項標記等資訊，不能讓乘積與索引錯配。若每個 tap 都直接多等一拍，cycle 成本也比方案二高；要利用 SRAM 等待空檔重疊工作，控制修改會更多。

**我的建議**
先考慮 **方案一，再視合成結果加入方案二**。兩者都保留目前單 MAC 架構，較容易驗證。

比較時看的是：

$$
\text{Area}\times\text{Clock period}\times\text{Execution cycles}
$$

**加 pipeline 的目的不是單純讓 slack 變正，而是用少量暫存器與額外拍數，換取更短的可用週期。** 是否划算，最後要靠合成與 gate 數據比較。