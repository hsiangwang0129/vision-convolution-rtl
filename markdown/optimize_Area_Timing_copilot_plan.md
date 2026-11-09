# Area × Time 優化總覽

## 方案索引

| 順序 | 獨立筆記 | 目前狀態 |
| --- | --- | --- |
| 1 | [連續讀取＋單 MAC Pipeline](optimize_01_streaming_mac.md) | 連續 reader／對齊已實作；本機官方、II=1、reset PASS，後端待驗證 |
| 2 | [像素重用＋四路 MAC](optimize_02_pixel_reuse_parallel_mac.md) | 架構提案，尚未實作 |
| 3 | [SRAM 選擇與面積](optimize_03_sram_area.md) | 比較與設計原則，尚未更換 SRAM |
| 4 | [邏輯、權重儲存與合成選項](optimize_04_logic_synthesis_area.md) | 實驗提案，尚未實作 |

## 基準與目前進度

先前通過公開 gate tb0～tb6 的版本：5.2 ns、Total cell area 約 178546.43 um^2，計分案例 tb1／tb2／tb3／tb5 合計 1017496 cycles。完整歷程見 [Slack 優化紀錄](optimize_slack_violation_copilot_plan.md)。

**目前 RTL 已完成連續 reader 與資料標記對齊，官方 tb0～tb6 本機 PASS，指定四案例合計 372768 cycles。** 單加乘法 stage 時曾因逐筆等待使 tb5／tb6 超時，失敗歷程保留於方案一。新版本的 lint／synthesis／gate 尚未執行；先前通過版的面積及報告不能代表目前 RTL，後端驗證完成後才更新填報數據。

### 本次 Cycles 改善摘要

相對先前通過後端的基準版：

| 測資 | 基準 cycles | 本次 cycles | 減少拍數 | 降幅 | 同 period 加速比 |
| --- | ---: | ---: | ---: | ---: | ---: |
| tb1／tb2（各自） | 162320 | 69640 | 92680 | 57.10% | 2.331 倍 |
| tb3 | 274472 | 98312 | 176160 | 64.18% | 2.792 倍 |
| tb4 | 274480 | 98320 | 176160 | 64.18% | 2.792 倍 |
| tb5／tb6（各自） | 418384 | 135176 | 283208 | 67.69% | 3.095 倍 |
| 計分合計：tb1＋tb2＋tb3＋tb5 | 1017496 | 372768 | 644728 | 63.36% | 2.730 倍 |

均以 5.2 ns 換算時，指定四案例由 5.2909792 ms 降為 1.9383936 ms。這是本機 RTL 的 cycles／同 period 時間比較，尚非新版本後端時序或 Area × Time 成績。完整定義、與 product REG 中間版的比較及超時資料的處理，見 [方案一改善紀錄](optimize_01_streaming_mac.md#cycles-改善完整比較)。

建議路線：保留通過版 → 單 MAC 連續管線 → 小型視窗重用 → 四路 MAC＋四輸出。每一步比較 Area × Time，而不只是 period 或 cell 數；Time 合計 tb1、tb2、tb3、tb5 的執行時間，不含影像載入。

$$
\mathrm{Area}\times\mathrm{Time}
=\mathrm{Total\ Cell\ Area}\times\mathrm{Clock\ Period}\times\sum\mathrm{Execution\ Cycles}
$$

共同驗證要求：六種模式、padding、reset、最後一筆、地址不重複、官方 watchdog、合成 setup 與 gate timing。四輸出版本需擴充自製 scoreboard，不能沿用只接受 port 1 的檢查器。

面試重點是先量出低利用率與記憶體瓶頸，再用管線和資料重用提高吞吐量，並以實測 Area × Time 證明取捨。目前方案一已有本機 cycles 實測，但缺新版本後端面積／時序；方案二～四仍為提案，不可宣稱已有實測收益。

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
