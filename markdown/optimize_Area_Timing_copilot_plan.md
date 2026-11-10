# Area × Time 優化總覽

最新更新（2026-11-11）：四路 RTL 不變，改用 `set_max_area 0`＋`compile_ultra`，Total cell area 由 243288.658656 降為 **218543.961451 um^2**，減少 **10.17%**。公開 gate tb0～tb6 在 5.2 ns 全 PASS／SPEC Error 0，cycles 不變；另補齊 ADFP RTL tb0～tb6 PASS 截圖，正式 report 已一致更新。完整 log 的 reset 後 timing／SDF 問題、無 latch 及 hidden patterns 尚未獨立確認。實驗比較與證據界線見 [EDA 合成面積優化](optimize_area_by_EDA_syntcl.md)。下方原四路版面積與 20.64%／71.61% 比較保留為 EDA 優化前的歷史基準，不是目前正式面積。

## 方案索引

| 順序 | 獨立筆記 | 目前狀態 |
| --- | --- | --- |
| 1 | [連續讀取＋單 MAC Pipeline](optimize_01_continuous_mac_pipeline.md) | 前版：本機官方、II=1、reset PASS；合成面積降 2.35%、slack 回報全 MET；gate 待驗證 |
| 2 | [像素重用＋四路 MAC](optimize_02_pixel_reuse_parallel_mac.md) | 目前 RTL 架構，EDA 優化前 area 243288.658656；最新 area 218543.961451 見第五項。跨組重用／雙 buffer 未實作 |
| 3 | [SRAM 選擇與面積](optimize_03_sram_area.md) | 比較與設計原則，尚未更換 SRAM |
| 4 | [邏輯、權重儲存與合成選項](optimize_04_logic_synthesis_area.md) | RTL 提案尚未實作；合成選項實驗結果見第五項 |
| 5 | [EDA 合成面積優化](optimize_area_by_EDA_syntcl.md) | 目前設定：compile_ultra＋set_max_area 0；area 218543.961451，5.2 ns 公開 gate 全 PASS，正式 report 一致 |

## 基準與目前進度

先前通過公開 gate tb0～tb6 的版本：5.2 ns、Total cell area 約 178546.43 um^2，計分案例 tb1／tb2／tb3／tb5 合計 1017496 cycles。完整歷程見 [Slack 優化紀錄](optimize_slack_violation_copilot_plan.md)。

**目前 RTL 為方案二：完整 tile 載入後，四路 MAC 計算四個相鄰 output，再由四埠輸出。** 官方 tb0～tb6、四路逐 tap 檢查、六模式 reset 與極端值測試本機 PASS；使用者另已提供公開 gate tb0～tb6 結果截圖，全部 PASS／SPEC Error 0，cycles 與 RTL 一致，計分合計 **212000 cycles**。目前只有組內重用，跨組保留像素與雙 buffer 尚未實作。ADFP 合成截圖顯示 Total cell area＝**243288.658656 um^2**、所列五條路徑 MET 0.00；正式 report 已更新、v2 草稿已刪除。完整 log 的 SDF／reset 後 timing 檢查與 hidden patterns 不由截圖保證。

方案一是先前單 MAC 連續 reader 版：372768 cycles、Total cell area＝174355.547410 um^2、使用者回報 slack 全 MET，gate 待驗證。單加乘法 stage 時曾因逐筆等待使 tb5／tb6 超時，失敗歷程保留於方案一；其面積不能當成目前四路 RTL 的面積。

### 目前 Cycles 比較

| 測資 | 後端通過基準 | 方案一 | 目前方案二 | 相對方案一降幅 |
| --- | ---: | ---: | ---: | ---: |
| tb1／tb2（各自） | 162320 | 69640 | 38920 | 44.11% |
| tb3 | 274472 | 98312 | 56328 | 42.70% |
| tb4 | 274480 | 98320 | 56336 | 42.70% |
| tb5／tb6（各自） | 418384 | 135176 | 77832 | 42.42% |
| 計分合計 tb1＋tb2＋tb3＋tb5 | 1017496 | 372768 | **212000** | **43.13%** |

均以 5.2 ns 換算：5.2909792 → 1.9383936 → **1.1024 ms**。方案二的公開 gate cycles 已與 RTL 對上；相對方案一同 period 加速約 1.758 倍。配合新合成面積，方案二面積增加 39.54%，按同 period 比較 **Area × Time 降低 20.64%**；相對舊正式 report 則降低 71.61%，不是實際加分比例。方案一 gate 尚未回報，不將這項數值比較當作兩版完整後端認證。硬體複製、實測與驗收見 [方案二](optimize_02_pixel_reuse_parallel_mac.md#6-這次實作真的有複製硬體嗎)；過去超時與 product REG 中間版見 [方案一](optimize_01_continuous_mac_pipeline.md#cycles-改善完整比較)。

### 歷史合成：方案一已證明什麼

2026-11-10 使用者提供伺服器 area 截圖，並回報 slack 全 MET：

| 指標 | 基準版 | 方案一版本 | 改善 |
| --- | ---: | ---: | --- |
| Total cell area | 178546.428143 um^2 | 174355.547410 um^2 | 減少 4190.880733 um^2，降幅 2.35% |
| 計分四案例 cycles | 1017496 | 372768 | 降幅 63.36% |
| Area × Time 比較，假設兩版皆 5.2 ns | 100% | 約 35.78% | 降幅約 64.22%，gate 待驗證 |

這證明方案一整體管線化在提高吞吐量的同時，合成總面積沒有變大、反而下降；不能據此將收益單獨歸因於移除 FSM，也不代表最高頻率提高。面積使用 **Total cell area**，不是截圖的 Total area＝552684.155595。這不是方案二的 area 證據。

Slack 全 MET 依使用者回報記錄，不能由 area 截圖推導所有 setup／hold／gate checks 均通過。實際 period 仍需核對；完整證據、面試更新及驗收界線見 [方案一合成紀錄](optimize_01_continuous_mac_pipeline.md#本次更動已證明與待驗證項目)。

建議路線：保留通過版 → 單 MAC 連續管線 → 小型視窗重用 → 四路 MAC＋四輸出。每一步比較 Area × Time，而不只是 period 或 cell 數；Time 合計 tb1、tb2、tb3、tb5 的執行時間，不含影像載入。

$$
\mathrm{Area}\times\mathrm{Time}
=\mathrm{Total\ Cell\ Area}\times\mathrm{Clock\ Period}\times\sum\mathrm{Execution\ Cycles}
$$

共同驗證要求：六種模式、padding、reset、最後一筆、地址不重複、官方 watchdog、合成 setup 與 gate timing。四輸出版本需擴充自製 scoreboard，不能沿用只接受 port 1 的檢查器。

面試重點：方案一是不同 tap 的 stage 重疊；方案二真的建立四路 product／sum，對不同 output 做資料平行並重用 pixel，但讀取與計算仍分階段。目前方案二已有本機驗證、合成 area、五條 MET 路徑與公開 gate tb0～tb6 結果截圖，正式 report 已選此版；按同 period 相對方案一的 Area × Time 改善 20.64%。完整 timing log 與 hidden patterns 尚未確認；方案三、四仍為提案。

## 原始探索紀錄（保留）

<details>
<summary>展開最初的工具與討論紀錄</summary>

Updated todo list

我會先對照目前單 MAC、SRAM 讀取握手，以及四個輸出通道的規格，找出最可能改善 Area × Time 的瓶頸，再按預期收益、實作風險與技術深度排序；這輪先提供方案，不改 RTL。


Searched for regex `port|parallel|four|4 個|4個|SRAM|buffer|Area|score` (`**/markdown/ta_discussion.md`), 58 results

Read , lines 180 to 365

Read , lines 760 to 880

Read memory 

目前最值得注意的不是閒置的輸出埠，而是單一 tap 的處理必須等 SRAM 回應、MAC 消費後，才能發下一筆請求。輸出埠變多不會自行加速這段流程；我會再確認記憶體使用限制，避免建議的平行化方案違反作業規格。


Ran terminal command:  python3 - <<'PY'
import fitz
import re
for name in ['1151_hw3_v1.pdf']:
    document = fitz.open('../../' + name)
    for number, page in enumerate(document, 1):
        blocks = [block[4].strip() for block in page.get_text('blocks') if re.search(r'SRAM|memory|register|buffer|performance|parallel|four output|4 output', block[4], re.I)]
        if blocks:
            print('PAGE', number)
            print('\n'.join(blocks))
PY

Searched for regex `always|posedge|negedge|CYCLE` (`**/1151_hw3/sram_4096x8/sram_4096x8.v`), 52 results

Read , lines 510 to 565

Ran terminal command:  python3 - <<'PY'
import fitz
pdf = fitz.open('../../1151_hw3_v1.pdf')
for index in [3, 5, 6, 9]:
    print('PAGE', index + 1)
    print(pdf[index].get_text())
PY

Searched for regex `\barea\s*:` (`**/1151_hw3/sram_*/*.lib`), 6 results

Read , lines 304 to 336

</details>
