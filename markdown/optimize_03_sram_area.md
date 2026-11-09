# 方案三：SRAM 選擇與面積

[回到優化總覽](optimize_Area_Timing_copilot_plan.md)

狀態：已比較 macro 面積，尚未更換 SRAM。這是記憶體架構評估，不等於必須實作 banking。

## 作業限制

官方要求至少使用一顆 SRAM；[TA Q37](ta_discussion.md#q37-sram-selection-and-output-storage) 允許使用任何提供的 SRAM macro。12-bit 輸出地址不表示需把全部結果存回內部 SRAM，結果可直接由輸出埠寫到 TB 的 output memory。

目前 64×64 unsigned 8-bit 影像需 4096 bytes。若仍採完整影像儲存，較小 macro 的總容量必須足夠；不能拿四顆 512×8 當成能保存完整影像的替代方案。

## Macro 面積比較

依本地 slow `.lib` cell area，加總相同容量的組合，未包含銀行選擇、mux 或其他周邊邏輯：

| 保存完整影像的組合 | 總容量 | Macro 面積約值 |
| --- | --- | ---: |
| 1 × 4096×8 | 4096 bytes | 131907 um^2 |
| 8 × 512×8 | 4096 bytes | 247583 um^2 |
| 16 × 256×8 | 4096 bytes | 332958 um^2 |

**小 SRAM 分 bank 不一定省面積。** 這組 macro 的 banking 可提高可並行讀取的頻寬，但同容量面積明顯增加，還需銀行映射與衝突處理。

## 對優化順序的影響

先前通過版本 Total cell area 約 178546.43 um^2，其中同一顆 4096×8 SRAM 約占 74%。保留它時，只壓縮控制邏輯的總面積改善有上限；增加少量 buffer／MAC 換取大量減少 cycles，可能更有利於 Area × Time。

因此建議先使用原本單顆大 SRAM，嘗試連續讀取及小型視窗重用。只有在證明單埠頻寬已成為瓶頸，且吞吐量提升足以抵銷面積成本時，再評估 banking。不能只以 macro 顆數或名稱判斷優劣。

若要改成較小儲存容量，必須另行證明條碼掃描、權重取得時機、影像只載入一次及後續卷積所需資料仍可完整處理；不能單純刪減容量後假設 line buffer 自動解決所有流程。

## 驗收與面試重點

比較同樣容量、目標頻寬與完整周邊邏輯後的 Total cell area、timing、cycles、Area × Time，並驗證 bank 衝突、地址映射、reset 與影像保持。

面試可說明使用實際 macro 資料做容量／頻寬／面積取捨，而非假設記憶體拆得越小越省。