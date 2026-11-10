# 使用 EDA 合成設定優化面積

更新日期：2026-11-11。

## 1. 實驗目的與固定條件

不改 RTL 功能與排程，只調整 Design Compiler 合成策略，比較面積及 timing。維持四路 MAC、單顆 4096×8 SRAM、worst-case library 與原本 5.2 ns 時序約束，不放寬其他限制。

- A：`compile`，原本公開 RTL／gate tb0～tb6 已回報 PASS 的四路版本。
- B：`compile_ultra`，已取得 ADFP 面積截圖；新版 timing 與 gate 結果尚未確認。
- C：`set_max_area 0` 加 `compile_ultra`，面積與 B 相同；使用者回報 timing 所列路徑皆 MET 0.00，並已提供 5.2 ns 公開 gate tb0～tb6 的 PASS 截圖。

正式 [report.txt](../1151_hw3/report.txt) 已更新為 C 的面積 218543.961451 um^2，保留 5.2 ns 與六組 cycles；本次公開 gate 結果與報告一致。這是 C 自己的 gate 結果，不是沿用 A 的 PASS。完整 log 的 reset 後 timing／SDF 問題、無 latch 及 hidden patterns 尚未獨立確認。

## 2. 實驗 B：只改 compile_ultra

原本：

```tcl
compile
```

替換為：

```tcl
compile_ultra
```

`compile_ultra` 使用更積極的算術、邏輯及 timing 最佳化策略，並可自動打平部分階層，讓工具跨模組邊界最佳化。它不是只壓面積的模式，也不保證一定比 `compile` 小或快。RTL 原始檔不會因此被修改，SRAM 固定 macro 也不會被打開化簡。

### 面積結果

以下依使用者提供的 ADFP 截圖整理，單位皆為 um^2。

| 項目 | A：compile | B：compile_ultra | 變化 |
| --- | ---: | ---: | ---: |
| Total cell area | 243288.658656 | 218543.961451 | 減少 24744.697205，約 10.17% |
| Combinational area | 78355.378546 | 56649.027182 | 減少約 27.70% |
| Noncombinational area | 33026.311359 | 29987.965519 | 減少約 9.20% |
| Macro/Black Box area | 131906.968750 | 131906.968750 | 不變 |
| Buf/Inv area，已包含於組合邏輯 | 7628.115612 | 6373.736966 | 不可重複加總 |

扣除固定 SRAM 後，standard-cell 面積由 111381.689906 降為 86636.992701，減少約 22.22%。

Cell 數由 6608 增至 6779，但總 cell area 仍下降：cell 數量與面積不是同一指標，不同種類或尺寸的 cell 面積不同。

B 的階層面積表只列出 `core`，符合自動打平階層後的表現；不能據此宣稱四路 MAC 被刪除，也不能再直接用 A 的算術子模組列逐項對照。總面積下降尚不足以判定是哪一段 RTL 貢獻最大。

作業面積使用 **Total cell area**，不是包含估算 Net Interconnect area 的 Total area。

### 已證明與待驗證

已取得 B 的面積下降及 SRAM macro 保留證據。尚未取得 B 的 timing／完整 gate log，不能宣稱此版 setup MET、無 latch或 reset 後無 timing violation。

相同 RTL 排程下預期 execution cycles 不變；目前已由 C 的公開 gate 確認，詳見第 5 節。B、C 面積相同不代表 netlist 完全相同，不能把 C 的 gate 結果直接當成 B 的驗證。

## 3. 實驗 C：加入 set_max_area 0

目前 [syn.tcl](../1151_hw3/02_SYN/syn.tcl) 的合成區段改為：

```tcl
uniquify
set_fix_multiple_port_nets -all -buffer_constants [get_designs *]
set_max_area 0
compile_ultra
```

`set_max_area 0` 設定面積目標，要求工具盡力降低面積；零不是實際可達成的面積，也不保證比 B 更小。仍須滿足原本 timing 約束，可能影響 cell 選擇、合成時間及最終 timing。

這輪只比 B 多加這一個設定，不另改 RTL、library 或 SDC。助教明確允許相關調整：

- [Q3：合成選項](ta_discussion.md#q3-synthesis-options)，允許 `compile_ultra`、`set_max_area`、`ungroup`。
- [Q32：面積優化](ta_discussion.md#q32-area-optimization)，明確允許在 `compile_ultra` 前使用 `set_max_area 0`。

## 4. ADFP 執行與比較

重跑會覆寫 Netlist／Report。先保存 B 的 netlist、SDF、DDC、報告、log 與當時的設定，再同步新的 C 設定。以下在 ADFP 的 `02_SYN` 目錄執行，假設備份目錄尚不存在：

```sh
mkdir backup_ultra_only
cp -R Netlist Report backup_ultra_only/
cp syn.tcl backup_ultra_only/
cp syn_ultra.log backup_ultra_only/
```

上方備份必須在同步 C 設定前執行，讓備份內的設定與 B 產物一致；若 log 名稱不同，使用實際檔名。備份後同步新的設定，再執行：

```sh
dc_shell-t -f syn.tcl | tee syn_ultra_area0.log
```

比較 A／B／C 的 Total cell area、setup slack、library、SRAM 保留及無 latch 證據；保留完整合成 log。C 已取得的結果見下一節，面積沒有進一步勝過 B。

通過合成檢查後，以該次新 netlist／SDF 在 5.2 ns 重跑公開 gate tb0～tb6，檢查 ALL DATA PASS、SPEC Error 0、合法案例各 4096 筆、cycles，以及完整 log 的 SDF 問題／reset 後 timing violation。不能只依 shell exit code 或面積截圖判定通過。

只有選定且驗證完成的版本才能更新正式報告；繳交的 RTL、合成設定、netlist／SDF、合成報告及 report 必須互相一致。

## 5. 實驗 C 結果與 5.2 ns 公開 gate 回歸

加入 `set_max_area 0` 後，Total cell area 仍為 218543.961451 um^2，組合／循序／macro 面積與 cell 數也與 B 相同，沒有額外面積收益。保留 C 設定，以對應目前產出的 netlist／SDF。使用者回報該輪 timing 所列 setup 路徑皆 MET 0.00；未取得完整原始 timing log，零也不表示有充足時序餘裕。

最初 gate 指令未指定 `CYCLE`，依目前 TB 預設使用 5.0 ns，與 5.2 ns 合成約束不同。tb0 PASS，但 tb1／tb2／tb3 出現大量 X 與資料／SPEC 錯誤；cycles 仍與預期一致，不能只靠 cycles 判定功能通過。改為明確指定 `+define+CYCLE=5.2` 後，公開 tb0～tb6 均 PASS，支持 clock 不一致是該次失敗的原因；未取得第一筆違規的完整 log，不推定特定 cell 或路徑為根因。

2026-11-11 使用者確認 gate 全部在 5.2 ns 通過，並提供以下結果截圖（tb3 見前一批截圖）：

| 測資 | 配置 | Execution cycles | Result writes | 結果 |
| --- | --- | ---: | ---: | --- |
| tb0 | K0／W0，非法配置 | 不填報 | 不做卷積 | ALL DATA PASS／SPEC Error 0 |
| tb1 | K3／W4 | 38920 | 4096 | ALL DATA PASS／SPEC Error 0 |
| tb2 | K3／W8 | 38920 | 4096 | ALL DATA PASS／SPEC Error 0 |
| tb3 | K4／W4 | 56328 | 4096 | ALL DATA PASS／SPEC Error 0 |
| tb4 | K4／W8 | 56336 | 4096 | ALL DATA PASS／SPEC Error 0 |
| tb5 | K5／W4 | 77832 | 4096 | ALL DATA PASS／SPEC Error 0 |
| tb6 | K5／W8 | 77832 | 4096 | ALL DATA PASS／SPEC Error 0 |

計分案例 tb1＋tb2＋tb3＋tb5 合計 212000 cycles，5.2 ns 下為 1.1024 ms。相對 A，cycles 與 period 不變，因此面積及 Area × Time 均改善約 10.17%，不是實際加分比例或 hidden patterns 保證。

後續 ADFP RTL 回歸：使用者補齊 tb0～tb6 的 ALL DATA PASS／SPEC Error 0 截圖，合法案例各 4096 筆，六組 cycles 與上表一致；其中 K4／W8 有重複截圖，不另算測資。截圖可見 RTL 使用 `+notimingcheck`，不將這項功能回歸當成 gate 時序證據，也不推定該輪 RTL 使用 5.2 ns。

截圖可確認公開功能結果，部分也顯示 SDF annotation 完成；但不能取代完整 log 的 SDF 問題與 reset 後 timing violation 檢查。此次未重新執行本機或遠端模擬，亦未修改 RTL、SDC 或合成設定。