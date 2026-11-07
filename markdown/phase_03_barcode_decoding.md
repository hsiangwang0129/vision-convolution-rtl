# Phase 03: Barcode Decoding

## 最新狀態（2026-11-08）

Phase 03 RTL 功能驗證完成：完整 46×10 合法條碼、單次 K/W 輸出及無合法結果的 0/0／finish 均已驗證。本文件前半保留逐步開發歷程，完整完成紀錄與公開案例命令在後半。

本機測試沒有 gate netlist 或 SDF。Gate-level simulation 需先在課程環境（如 ADFP server）以 DC 合成，再使用 VCS、netlist、SDF、standard-cell 及 SRAM 模型驗證；官方 TB 的 `SDF` 區塊只是支援延遲標註，不會自動合成或切換成 gate 測試。

目前在 `main` 整理 commit／push，不另開 branch 或 PR；下一階段是 Phase 04 權重接收。

## 單列候選與符號回歸指令

在 `1151_hw3` 目錄執行，需先安裝 `iverilog` 與 `vvp`：

```sh
iverilog -g2012 -Wall -s barcode_start_tb \
  -o /tmp/test_barcode_start.vvp \
  local_tests/test_barcode_start.v \
  01_RTL/core.v \
  sram_4096x8/sram_4096x8.v \
  && vvp /tmp/test_barcode_start.vvp
```

`&&` 表示編譯成功後才執行模擬，避免執行舊的模擬檔。

## Start C 子步驟的預期結果（歷史紀錄）

- 尚未宣告 `start_valid`、`start_addr`：TB 無法找到內部訊號，編譯失敗。
- 已宣告訊號並 reset 為 0，但尚未實作搜尋：模擬應執行到最後，出現 `Expected one hit, got 0`。這是功能尚未實作時的預期失敗。
- 完成搜尋後：應只找到地址 16 的 Start C；拒絕地址 80 的錯誤 bit 圖樣，以及地址 188 的跨列圖樣。

通過時應顯示：

```text
PASS: Start C detected; wrong-bit and cross-row rejected
```

此階段只驗證 Start C 候選搜尋，不驗證 K、W、Stop 或完整條碼解碼。

## 收集 K 的 11 bits（開發歷程）

沿用上方指令與同一份 TB，新增以下圖樣：

| 區段 | 像素地址 | LSB 圖樣 |
| --- | --- | --- |
| Start C | 16～26 | `11010011100` |
| K=03 | 27～37 | `10010011000` |

此步只收集 K 的原始 11 bits，尚不轉換成數值 3，也不處理 W、Stop。

當時 core 只宣告並 reset `k_symbol_valid`、`k_symbol`，尚未實作收集。曾確認可以編譯，且測試出現預期失敗：

```text
K valid mismatch: expected 1, got 0
```

收集邏輯的目標：

- 消費地址 26 的像素時，Start C 搜尋區塊產生 `start_valid`。
- 下一拍收集區塊看到 `start_valid=1`，同時消費地址 27 的第一個 K bit，不能再多等一拍。
- 消費地址 37 的第 11 個 K bit 後，輸出 `k_symbol=11'b10010011000`，並讓 `k_symbol_valid` 有效一拍。
- 其餘拍的 `k_symbol_valid` 必須為 0；整張影像只應有一次 K 輸出。

新增檢查通過時應顯示：

```text
PASS: K symbol collected from pixels 27 through 37
```

此處仍是簡化的 Start C + K 測試，不是完整 46×10 條碼的驗證。

## 開發歷程：K/W 解碼與 Stop 驗證

沿用上方測試指令。已完成 K/W 的 11-bit 收集、跨列中止、查表與單拍完成通知，以及 Stop 的 13-bit 收集與固定圖樣驗證。

### W 與 K 的差異

| 項目 | K | W |
| --- | --- | --- |
| 開始收集的通知 | `start_valid` | `k_symbol_valid` |
| 合法數值 | 3、4、5 | 4、8 |
| 不合法查表結果 | `k_value=0`，`k_value_valid=1` | `w_value=0`，`w_value_valid=1` |

W 必須在看到 `k_symbol_valid` 時收下第一個 bit，不能等 `k_value_valid`：K 查表多一拍，等到數值解碼完成才開始收集會漏掉第一個 W bit。以第一個測試候選為例：

```text
Start C：地址 16～26
K：      地址 27～37
W：      地址 38～48
```

消費地址 37 後產生 `k_symbol_valid`；下一拍 W 收集區塊消費地址 38，同時 K 解碼區塊產生 `k_value_valid`。

core 的 W 收集與查表區塊前已用註解標注啟動訊號和合法值的差異。兩種 value-valid 都代表解碼完成，不代表設定合法；即使 K 不合法，此階段仍做 W 結構解碼，後續控制才決定是否捨棄候選或執行卷積。

### 已驗證

- K=3、4、5，以及 K=6 解碼為 0，通知只有效一拍。
- W=4、8，以及 W=6 解碼為 0，通知只有效一拍。
- W 第一個 bit 不遺失，包括 K 不合法時。
- K 跨列候選被拒絕，不會啟動 W 收集。
- W 收集中跨列，或第一個 W bit 已在下一列，都中止收集。
- 中止後仍可處理下一個正常候選。
- W 最後一個 bit 位於欄 63 時，符號收集仍可完成。
- Phase 02 loader 回歸通過，4096 個像素 LSB 的時序與地址對齊不變。

在 K/W 子步驟完成時，尚未驗證 10-pixel 高度或完整候選的設定管理；外部 K/W 設定輸出也尚未實作。這些項目現已完成，見下方 Phase 03 完成紀錄；權重與卷積仍待後續階段。列尾 W 案例是符號層級測試，不代表後方仍能容納 Stop。

## Stop 的 13-bit 收集與驗證

正式名稱是 Stop Symbol，固定圖樣為 `13'b1100011101011`。它不是另一種 Start C 搜尋，也不需要將圖樣查表轉成數字。

| 項目 | Start C | Stop |
| --- | --- | --- |
| 長度 | 11 bits | 13 bits |
| 啟動方式 | 有效像素持續移入視窗 | `w_symbol_valid` 啟動收集 |
| 位置 | 每列任意候選起點 | W 後緊接的 13 個像素 |
| 比較方式 | 逐像素滑動比較 | 收滿一次後比較 |
| 跨列 | 重建視窗，不拼接兩列 | 中止未完成收集，不輸出有效 |

以第一筆測試為例：

```text
Start C：16～26
K：      27～37
W：      38～48
Stop：   49～61
```

消費地址 48 後產生 `w_symbol_valid`；下一拍 Stop 收集區塊立即收下地址 49 的第一個 bit。不能等 `w_value_valid`，否則會晚一拍。

Stop 使用 13-bit `stop_symbol` 和 4-bit `stop_count`。計數原值為 12 時，再收一個 bit 就完成 13 bits，並產生單拍 `stop_symbol_valid`。下一拍檢查完整暫存的圖樣：

| `stop_check_valid` | `stop_match` | 意義 |
| --- | --- | --- |
| 0 | 任意 | 這拍沒有新的檢查結果 |
| 1 | 1 | 13-bit 圖樣與 Stop 相符 |
| 1 | 0 | 已檢查，但圖樣不符 |

`stop_symbol_valid` 和 `stop_check_valid` 都只有效一拍；`stop_match` 在沒有新檢查時保留舊值，因此只能搭配 `stop_check_valid` 使用。

### Stop 測試結果

先以 reset 骨架執行測試，確認 `Stop valid mismatch: expected 1, got 0`，再實作收集與比較。完整本地測試於 92218 ns 通過：

- 正確 Stop 匹配。
- 最後一個 bit 翻轉時，收集完成但匹配為 0。
- 正確 Stop 偏移一格時不匹配，不會繼續滑動尋找替代圖樣。
- 沒有前面有效的 W 收集完成事件，孤立 Stop 不會啟動收集。
- Stop 中途跨列，或第一個 Stop bit 已在下一列，都中止。
- 錯誤或中止後，下一個候選仍可正常驗證。
- 最後一個 Stop bit 在欄 63，以及地址 4095 的管線排空情況均通過。
- 原本 K/W 測試及 Phase 02 loader 回歸均通過。

TB 會在最後一筆 SRAM 請求後多等時脈，讓像素擷取、Stop 收集及 Stop 檢查都完成。地址 4095 的案例僅驗證符號管線，不驗證條碼 10-pixel 高度。

Stop 匹配不等於整個設定合法。Stop 子步驟之後，還需要同一候選的 K/W、位置與高度驗證，以及搜尋結束後的設定選擇和同時對外輸出；這些項目的最新結果如下。

## Phase 03 完成紀錄（2026-11-08）

- `barcode_window` 逐像素收集 46 bits；同列 Start C／Stop 符合時產生 raw candidate，保留完整 bits 與起點地址。
- 從該候選的 K/W bits 查出六種合法模式；非法候選不更新高度追蹤，不會被當作合法條碼。
- 六種合法圖樣在 64-pixel 列內無法重疊，因此使用單組模式、欄位、最後列號及計數。模式／欄位不同或缺列後重新從 1 計數，不必保存 19 組狀態。
- 相同模式、相同欄位、連續 10 列才產生單拍 `barcode_verified`；左上角地址為第 10 列候選地址減去 576。
- `scan_done` 等待 `read_finished` 且 read／pixel／candidate 管線皆空，避免漏掉地址 4095 的候選。
- 配置只輸出一次，valid1/2 同拍且只有一拍，data1/2 為 K/W。沒有合法結果時輸出 0/0 並 finish；合法時不 finish，後續仍須接收權重與卷積。

### 已通過的驗證

- `barcode_start_tb`：原有 Start/K/W/Stop、六個 raw candidate、單拍 valid 與資料保持回歸通過，92218 ns 結束。
- `barcode_height_tb`：22 個高度／外部配置案例通過，2029508 ns 結束。涵蓋六模式、缺列、換欄、模式改變、非法 K/W、重新累積、空圖，以及最後 pixel 的合法／非法／不足 10 列候選。
- `loader_tb`：完整 4096-byte SRAM 寫入、讀回與像素地址／LSB 管線回歸通過，92207 ns 結束。
- 官方 `tb0`：使用原始 `testbed` 完整執行，K/W=0/0，`Total SPEC Error: 0`，46130 ns 結束。
- 公開 `tb1`～`tb6`：`public_config_tb` 例化官方 `testbed`，沿用送影像與官方配置比對，再監看至掃描結束後，驗證單拍 valid、不重複輸出、資料保持及 finish=0。

| 公開案例 | 預期 K/W | 配置結果 |
| --- | --- | --- |
| tb1 | 3 / 4 | PASS |
| tb2 | 3 / 8 | PASS |
| tb3 | 4 / 4 | PASS |
| tb4 | 4 / 8 | PASS |
| tb5 | 5 / 4 | PASS |
| tb6 | 5 / 8 | PASS |

### 高度／配置回歸命令

在 `1151_hw3` 目錄執行：

```sh
iverilog -g2012 -Wall -s barcode_height_tb \
  -o /tmp/test_barcode_height.vvp local_tests/test_barcode_start.v \
  01_RTL/core.v sram_4096x8/sram_4096x8.v && vvp /tmp/test_barcode_height.vvp
```

### 公開案例重跑命令

以下命令在 `1151_hw3/01_RTL` 執行，不定義 `FSDB` 或 `SDF`，使用本機 Icarus RTL 模擬。

```sh
for pattern in tb1 tb2 tb3 tb4 tb5 tb6; do
  iverilog -g2012 -Wall -D"$pattern" -s public_config_tb \
    -o /tmp/test_public_config.vvp \
    ../00_TESTBED/testbench.v ../local_tests/test_barcode_start.v \
    core.v ../sram_4096x8/sram_4096x8.v && \
    vvp /tmp/test_public_config.vvp || break
done

iverilog -g2012 -Wall -Dtb0 -s testbed \
  -o /tmp/test_official_tb0.vvp ../00_TESTBED/testbench.v \
  core.v ../sram_4096x8/sram_4096x8.v && vvp /tmp/test_official_tb0.vvp
```

官方 TB 可能印出 Stage 2 標題或短權重檔的 `$readmemh` 警告；Wrapper 並未驗收權重或卷積，只等待配置及掃描驗證完成後結束。配置 PASS 不代表完整官方 tb1～tb6 通過。這次未修改官方 TB 或 RTL。

Phase 03 已完成；下一階段為權重接收。權重／卷積整機、合成面積與時序、gate-level 模擬及效能均尚未驗證。