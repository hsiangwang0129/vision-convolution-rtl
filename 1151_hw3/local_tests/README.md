# 本地 RTL 測試操作筆記

## 最新驗證狀態（2026-11-08）

Phase 03 RTL 功能驗證完成；權重接收與卷積尚未實作。本機使用 Icarus Verilog，不含 gate netlist 或 SDF 時序驗證。

| 頂層 module | 測試檔案 | 驗證範圍與結果 |
| --- | --- | --- |
| `loader_tb` | [test_loader.v](test_loader.v) | 非同步 reset、輸入握手、4096-byte SRAM 寫入／讀回、pixel LSB 管線，PASS |
| `barcode_start_tb` | [test_barcode_start.v](test_barcode_start.v) | Start/K/W/Stop、六個 raw candidate、單拍 valid 與資料保持，PASS |
| `barcode_height_tb` | [test_barcode_start.v](test_barcode_start.v) | 六種模式、連續 10 列及外部配置，22 個案例 PASS |
| `public_config_tb` | [test_barcode_start.v](test_barcode_start.v) 加官方 TB | 公開 tb1～tb6 配置專用 Wrapper，六組 PASS；不驗收卷積 |
| `testbed` + `tb0` define | [官方 testbench.v](../00_TESTBED/testbench.v) | 完整非法配置流程，`Total SPEC Error: 0`；不使用 Wrapper |

Wrapper 是包住官方 `testbed` 的測試 module，不是模擬器，也不會強迫 RTL 輸出答案。它沿用官方影像與配置比對，再監看到掃描結束，確認不重複輸出、valid 只有一拍且合法時 finish=0，最後主動結束模擬。

完整測試內容與公開案例命令見 [Phase 03 筆記](../../markdown/phase_03_barcode_decoding.md)。以下 SRAM smoke 記錄保留為最初的開發歷程，不代表目前整體只測了 SRAM 啟動。

## 本地功能回歸命令

在 `1151_hw3` 目錄執行，產物放在 `/tmp`，不提交模擬產物。

```sh
iverilog -g2012 -Wall -s loader_tb -o /tmp/test_loader.vvp \
  local_tests/test_loader.v 01_RTL/core.v sram_4096x8/sram_4096x8.v \
  && vvp /tmp/test_loader.vvp

iverilog -g2012 -Wall -s barcode_start_tb -o /tmp/test_barcode_start.vvp \
  local_tests/test_barcode_start.v 01_RTL/core.v sram_4096x8/sram_4096x8.v \
  && vvp /tmp/test_barcode_start.vvp

iverilog -g2012 -Wall -s barcode_height_tb -o /tmp/test_barcode_height.vvp \
  local_tests/test_barcode_start.v 01_RTL/core.v sram_4096x8/sram_4096x8.v \
  && vvp /tmp/test_barcode_height.vvp
```

需以 `-s` 選擇 top，不能同時啟動檔案內所有 TB。`public_config_tb` 僅用於合法的 tb1～tb6；tb0 應選官方 `testbed` 完整執行。

## 早期 SRAM smoke 測試範圍

`test_sram.v` 是獨立的 SRAM testbench，頂層 module 名稱為 `test_sram`。

- `CLK` 初始為 0，每隔 5 ns 反相一次，週期為 10 ns。
- `CEN=1` 表示停用 SRAM，目前不進行讀寫。
- `WEN=1`、`A=0`、`D=0`，讓控制與資料輸入具有確定值。
- `#30 $finish` 在 30 ns 結束模擬。

這一步只確認原始碼能編譯、模擬能啟動並正常結束，尚未驗證 SRAM 讀寫正確性。設定 `A=0`、`D=0` 不會清空 SRAM 內容。

## 測試指令

先切換到作業根目錄，後續相對路徑都以這裡為起點：

```sh
cd /Users/shawn/Desktop/CVSD/HW/HW3/1151_hw3
```

編譯成功後執行模擬：

```sh
iverilog -g2012 -Wall -s test_sram \
  -o /tmp/test_sram.vvp \
  local_tests/test_sram.v \
  sram_4096x8/sram_4096x8.v \
  && vvp /tmp/test_sram.vvp
```

## 指令逐項說明

| 部分 | 意思 |
|---|---|
| `cd /Users/shawn/Desktop/CVSD/HW/HW3/1151_hw3` | 切換到作業根目錄，讓下方相對路徑能找到檔案。 |
| `iverilog` | 使用 Icarus Verilog 編譯原始碼，產生供模擬執行的程式。 |
| `-g2012` | 使用 SystemVerilog 2012 語法模式，也能編譯目前這份 Verilog。 |
| `-Wall` | 開啟多種編譯警告，協助找出問題；不代表能偵測所有問題。 |
| `-s test_sram` | 指定模擬頂層為 `module test_sram`。這裡填 module 名稱，不是檔案名稱。 |
| `-o /tmp/test_sram.vvp` | 指定編譯產物的路徑與名稱，放在暫存目錄 `/tmp`。 |
| `local_tests/test_sram.v` | 提供 testbench 原始碼，負責產生時脈、控制輸入與結束模擬。 |
| `sram_4096x8/sram_4096x8.v` | 提供 testbench 中例化的 SRAM module 原始碼。編譯器不會只靠 instance 名稱自動找到它。 |
| 行尾的 `\` | Shell 的續行符號，表示下一行仍屬於同一個指令；後面不要加空白。 |
| `&&` | 只有前面的編譯成功，才執行後面的模擬，避免編譯失敗後誤跑舊產物。 |
| `vvp` | 執行 Icarus Verilog 產生的模擬程式，讓模擬時間開始推進。 |
| `/tmp/test_sram.vvp`（接在 `vvp` 後面） | 指定這次要執行哪一個編譯產物，必須與 `-o` 指定的位置一致。 |

`iverilog` 負責編譯，`vvp` 負責執行模擬，兩者是不同步驟。只有編譯成功，不代表電路功能正確。

## 預期結果

通常會看到類似訊息，行號與顯示格式可能因工具版本而不同：

```text
local_tests/test_sram.v:32: $finish called at 30000 (1ps)
```

`30000 ps = 30 ns`，符合 testbench 中的 `#30 $finish`。原始碼的 `` `timescale 1ns/1ps `` 表示延遲單位為 1 ns、時間精度為 1 ps。

目前沒有 `$display` 或 `$monitor`，因此不會印出每次時脈或訊號變化，也沒有自動比較資料並回報 PASS/FAIL。正常結束只是目前階段的檢查目標。

## 常見問題

| 現象 | 檢查方向 |
|---|---|
| `command not found: iverilog` 或 `vvp` | 確認已安裝 Icarus Verilog，且執行檔位於 shell 的 `PATH` 中。 |
| `No such file or directory` | 確認已執行上面的 `cd`，並檢查來源檔案路徑。 |
| 找不到頂層 module | `-s` 後應為 `test_sram`，必須與原始碼的 module 名稱一致。 |
| `Unknown module type: sram_4096x8` | 確認編譯指令包含 SRAM 模型原始碼。 |
| 沒有時脈或資料輸出訊息 | 目前未加入列印訊號的程式，這是預期行為。 |