# 方案四：邏輯、權重儲存與合成選項

[回到優化總覽](optimize_Area_Timing_copilot_plan.md)

狀態：實驗提案，以下項目尚未實作。它們可逐項量測，不需等到四路 MAC 完成才評估；避免同時改多項而無法判斷原因。

## 權重儲存分四個 Byte Bank

目前一筆 32-bit 輸入會更新最多四個權重位置，使用 `weight_count` 與加 1／2／3 的動態索引。可嘗試依 weight index 的低兩位分 bank，讓每個 byte lane 對應固定 bank，再以高位選擇位置。

目標是簡化寫入解碼與選擇邏輯，不保證一定減少面積。仍需處理 K=3／4／5 的有效數量與最後一筆不足四個權重、讀取端的 bank 選擇及 signed W4／W8 解讀。

## 只移除不必要的 Datapath Reset

只考慮在首次有效使用前保證已初始化的資料暫存器；保留控制、valid 與對外輸出的 reset。資料內容未知但 valid=0 的狀態，不能影響地址、寫入、輸出或其他控制。

可能減少 reset fanout 與部分元件成本，但也可能改變 cell 選擇及 timing，需實測。必測管線中途 reset、解除後沒有舊交易、新影像／權重重新載入，以及 SRAM 不能因 reset 被誤寫或清空。

## 位寬必須先證明

最大負值累加幅度可達 25 × 255 × 128 = 816000，signed 20-bit 的負範圍只到 −524288，因此不能任意縮掉目前 21-bit accumulator。規格亦禁止中途截斷以改變計算結果。

乘法 RTL 的顯式延伸不代表合成後一定保留同樣大的乘法器；應先看實際推導位寬與 cell 組成，再判斷是否有可移除的硬體，不能只靠原始碼字面大小估計收益。

## 合成選項分開實驗

[TA Q3](ta_discussion.md#q3-synthesis-options) 允許 `compile_ultra` 等合成選項；[TA Q32](ta_discussion.md#q32-area-optimization) 允許 `set_max_area 0`。它們提供另一組最佳化目標／策略，不保證 area 或 timing 必然改善。

固定 RTL、library 與其他條件，逐項比較，保留每次 netlist、SDF、設定與報告。SDC 仍遵守課程允許範圍，不以放寬其他約束、關閉 timing checks 或隨意設 false path 製造通過。

## 驗收與面試重點

每項實驗都需六模式功能與 reset 回歸、setup MET、gate 符合規格，再比較 Total cell area、period、指定測資總 cycles 及 Area × Time。降低 cell 數或 reset 數量本身不是最終目標。

面試可展示如何先建立可驗證的假設，再用受控實驗找出真正的面積／時序貢獻，而不是只嘗試工具選項。