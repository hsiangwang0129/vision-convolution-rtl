# 方案二：像素重用＋四路 MAC

[回到優化總覽](optimize_Area_Timing_copilot_plan.md)

狀態：架構提案，尚未實作。建議先完成並驗證 [方案一的單 MAC 連續管線](optimize_01_streaming_mac.md)。此編號屬於 Area × Time 計畫，不是先前 Slack 紀錄中的結果處理拆拍方案二。

## 為什麼不是只啟用輸出 2～4？

通道 2～4 是輸出介面，不是計算資源。若只有單 MAC，算完後將四筆結果湊成同拍輸出，不能顯著減少原本的運算工作。

目標改為同時計算同一列相鄰四個 output：四組乘法器、四個 accumulator，共用同一個 kernel weight；小型 tile buffer 每拍提供四個來源像素，完成後從四埠寫入四個不同地址。配置階段仍維持原本協定。

## 如何重用重疊視窗？

四個相鄰 output 的輸入聯集大小為 K × (K+3)。以 K=5 為例：

```text
各自讀完整視窗：4 × 5 × 5 = 100 個像素
共享重疊部分：  5 × (5+3) = 40 個像素
```

向右移動四個 output 後，保留重疊部分，只補入 4 × K 個新像素；K=5 時為 20 個。不需複製四份完整影像，影像仍保存在單埠 SRAM。

以雙 buffer 嘗試重疊預取與運算，但 buffer 的搬移、讀埠選擇與面積也是成本，不能只計算儲存的 bits。

## 頻寬仍是限制

若單埠 SRAM 最多每拍讀一個像素，且忽略 padding、預取啟動及控制成本，穩態每組四個 output 的間隔至少受下表限制：

| K | 補入像素需要的讀取拍數 4K | 四路 MAC 的理想運算拍數 K^2 | 主要限制 |
| --- | --- | --- | --- |
| 3 | 12 | 9 | 記憶體頻寬 |
| 4 | 16 | 16 | 讀取與運算相當 |
| 5 | 20 | 25 | 運算 |

這是理想下界，不是實測預測。Double buffering 不能突破單埠記憶體頻寬，因此不能宣稱四路 MAC 一定有四倍總加速。影像邊界、padding、跨 output row 與重新填入 buffer 都需另外處理。

## 驗證與面試重點

官方規格允許任意輸出順序，但同拍不能寫到相同地址，所有輸出同步於 clock 上升沿。應擴充自製 scoreboard 監看四個埠，使用地址記錄完整性與重複寫入，不能只假設 port 1 的循序輸出。

必測六種 K/W、四路 weight broadcast、padding、列尾、最後四筆、buffer 交接、reset 清除有效標記及 finish 時機。每一步量測 area、period、cycles 與 Area × Time。

面試可討論 spatial reuse、weight broadcast、double buffering 與計算／頻寬平衡；須將理論下界與實測成果分開。