# 本地 RTL 測試操作筆記

## 最新驗證狀態（2026-11-08）

Phase 03／04 RTL 功能驗證完成；Phase 04 六種 K/W 原始權重接收、signed Q0.7 解讀、接收中 reset／新影像恢復與非法配置拒收均通過，官方 tb0 完整非法流程亦重跑通過。卷積尚未實作。本機使用 Icarus Verilog，不含 gate netlist 或 SDF 時序驗證。

Phase 05 單次乘法函式通過 69,632 組合法輸入與 7 個定向案例；21-bit signed 累加函式通過逐次加總、六種 K/W 的正負／交錯序列與 327,680 次額外加法；rounding／clamp 通過完整 signed 21-bit 範圍，共 2,097,152 個最終輸出。各函式單元測試通過，實際資料流與整體卷積尚未驗證。

`CHAIN_ONLY=1` 已通過六種 K/W × 五種 pattern，共 30 組算術串接與 500 項乘積／累加比對。涵蓋半整數（sum=192、output=2）、零 pixel／零 weight、首尾正負抵消（output=0）、全負極值（output=0）及全正飽和（output=255）。K5 負值總和為 -816000，W8 正值總和為 809625；全部逐項 sum 與最終輸出均符合獨立 reference。Phase 05 算術單元驗證完成；不驗收 SRAM、padding、clocked MAC 或完整卷積，這些留在 Phase 06。

| 頂層 module | 測試檔案 | 驗證範圍與結果 |
| --- | --- | --- |
| `loader_tb` | [test_loader.v](test_loader.v) | 非同步 reset、輸入握手、4096-byte SRAM 寫入／讀回、pixel LSB 管線，PASS |
| `pixel_reader_tb` | [test_loader.v](test_loader.v) | Phase 06 獨立單筆 SRAM reader，4096 地址／延遲擷取／padding／busy 拒收／idle 空拍／非同步 reset 中斷與恢復／記憶體保持全數 PASS；尚未接入 core 或 MAC |
| `point_mac_tb` | [test_barcode_start.v](test_barcode_start.v) | Phase 06 隔離單點 MAC，四處運算修正後，六種模式／權重配對／空拍／busy 時拒絕重新 start／最後一項／結果單拍／reset 與恢復，共 13 個單點案例全數 PASS；此測試以 TB force 繞過 reader／pending，未驗收串接或正式輸出 |
| `reader_mac_tb` | [test_barcode_start.v](test_barcode_start.v) | Phase 06 reader 回應接 MAC，三處 pending 運算完成；六種模式／100 tap（36 padding、64 SRAM 讀取）／每項單次請求／pending／sum／結果／記憶體保持全數 PASS；TB 提供來源位置、獨立 SRAM 與強制交接資格，未驗收正式 SRAM mux、座標迴圈或輸出 |
| `tap_walk_tb` | [test_barcode_start.v](test_barcode_start.v) | 共用 reader_mac_tb 的 WALK_LOCATION 模式，四處 TAP 運算完成；六種 K/W × 六個位置，共 36 單點／600 tap 全數 PASS，涵蓋獨立位置 reference、完整 SRAM、座標保持／padding／pixel／pending／sum／結果／記憶體保持；TB 提供輸出座標、start、獨立 SRAM 與強制交接資格，不 force 來源位置或 pixel，不驗收正式 SRAM mux、自動 start、輸出迴圈或中途 reset |
| `sram_handoff_tb` | [test_barcode_start.v](test_barcode_start.v) | CORE_MEMORY 模式使用 core 內 SRAM，正式輸入載入影像；掃描期間 start 等待交接、4096 pixel／LSB／管線尾端、缺權重拒絕交接、mux、結果與影像保持，共 37 單點／609 tap 全數 PASS；不 force 授權、Q、mux 或 pixel。TB 提供模式、權重與 start；不驗收正式配置／權重接收、自動 start、輸出或中途 reset |
| `auto_first_point_tb` | [test_barcode_start.v](test_barcode_start.v) | AUTO_FIRST 模式使用 core SRAM 與真正自動 start，改為第一點前段驗證；新版 POINT 框架下六模式／100 tap PASS，檢查權重早到／晚到、第一點 start／結果、reset 及影像保持，之後 reset，不要求持續閒置；TB 提供模式／權重，不驗收後續點、正式配置流程、輸出或運算中途 reset |
| `barcode_start_tb` | [test_barcode_start.v](test_barcode_start.v) | Start/K/W/Stop、六個 raw candidate、單拍 valid 與資料保持，PASS |
| `barcode_height_tb` | [test_barcode_start.v](test_barcode_start.v) | 六種模式、連續 10 列及外部配置，22 個案例 PASS |
| `barcode_height_tb`，`WEIGHT_ONLY=1` | [test_barcode_start.v](test_barcode_start.v) | 六種 K/W 原始 byte 接收及 signed 解讀、有效數量、valid 空拍、尾端／多餘資料不寫入、影像保持及完成後控制 reset，六組 PASS；不驗收卷積 |
| `barcode_height_tb`，`DECODE_ONLY=1` | [test_barcode_start.v](test_barcode_start.v) | W4／W8 各 256 種 byte 的 signed Q0.7 解讀及 signed 延伸，PASS |
| `barcode_height_tb`，`CONTROL_ONLY=1` | [test_barcode_start.v](test_barcode_start.v) | 24／25 權重途中非同步 reset、W8→W4 新影像恢復，以及非法 K／非法 W／空影像完成後拒收，PASS |
| `barcode_height_tb`，`MULTIPLY_ONLY=1` | [test_barcode_start.v](test_barcode_start.v) | unsigned pixel × signed W4／W8，全部合法輸入及 16-bit 完整乘積，PASS；不驗收累加或卷積 |
| `barcode_height_tb`，`ACCUMULATE_ONLY=1` | [test_barcode_start.v](test_barcode_start.v) | signed 延伸、21-bit 逐次加總、9／16／25 項正負極值與交錯序列，PASS；不驗收 clock 控制或卷積 |
| `barcode_height_tb`，`ROUND_ONLY=1` | [test_barcode_start.v](test_barcode_start.v) | 半整數、0／255 邊界、負值 clamp 與全部 signed 21-bit 輸入的最終輸出，PASS；不驗收 clock 控制或卷積 |
| `barcode_height_tb`，`LOCATION_ONLY=1` | [test_barcode_start.v](test_barcode_start.v) | Phase 06 來源座標／padding／地址，八個定向案例、204800 組合法位置、253 個不支援的 K 值及六個非法視窗 index 全數 PASS；不驗收 SRAM 或 MAC |
| `barcode_height_tb`，`CHAIN_ONLY=1` | [test_barcode_start.v](test_barcode_start.v) | 六種 K/W × 半整數／零／抵消／負值／飽和，30 組、500 項逐項乘積／累加與最終輸出 PASS；不驗收 SRAM／clock 控制 |
| `public_config_tb` | [test_barcode_start.v](test_barcode_start.v) 加官方 TB | 公開 tb1～tb6 配置專用 Wrapper，六組 PASS；不驗收卷積 |
| `public_first_point_tb` | [test_barcode_start.v](test_barcode_start.v) 加官方 TB | VERIFY_FIRST 模式，無 force；檢查正式輸入、權重握手／byte、獨立 row-major sum／結果與影像保持，第一點完成即結束，不再限制後續點不能啟動；舊單次版本 tb1～tb6 PASS，新版前段模式 tb1 重測 PASS；不驗收官方 golden、正式卷積方向、結果輸出、整張影像或 finish |
| `public_first_output_tb` | [test_barcode_start.v](test_barcode_start.v) 加官方 TB | VERIFY_FIRST／VERIFY_OUTPUT 前段模式，新版 POINT 框架下 tb1～tb6 重測全數 PASS；正式輸入無 force，第一筆在 MAC 結果後下一個上升沿從埠 1 送出，位址 0、獨立數值正確，官方 TB 捕捉一筆後主動結束；不要求 20 拍不能再啟動，不驗收後續點、官方 golden、正式卷積方向或運算中途 reset |
| `public_image_walk_tb` | [test_barcode_start.v](test_barcode_start.v) 加官方 TB | 使用者完成 POINT 並修正後，tb1～tb6 整張影像全數 PASS；VERIFY_IMAGE 模式，正式輸入無 force，檢查 4096 個循序座標／start／結果／埠 1 位址與獨立 row-major sum／數值、每點 tap 握手數、座標保持、影像不變與最後輸出後才 finish。原 47157.5ns 停住為 X 框架歷史紀錄；此 Wrapper 不比較官方 golden，也不驗收 DONE 後長時間保持或運算中途 reset |
| `integrated_reset_tb` | [test_barcode_start.v](test_barcode_start.v) | 獨立 driver／monitor，直接使用官方影像／權重／golden，無內部 force、不需官方 testbed。reader READ 等待、MAC 非零部分累加、兩點交接三種 reset 時機，跨 tb1→tb6、tb2→tb5、tb3→tb4、tb4→tb3、tb5→tb2、tb6→tb1；非同步清除、SRAM 快照保持、解除後無舊交易、新權重與影像重新載入、24576 筆恢復後 golden 結果、每輪 20 拍 DONE 閒置皆 PASS，8861980.5ns。初版 1000 拍等待未涵蓋掃描尾端，擴為 6000 拍後重跑 PASS；不代表所有 reset 相位已窮舉 |
| `testbed` + `tb1`～`tb6` define | [官方 testbench.v](../00_TESTBED/testbench.v) | 使用者完成 POINT 並修正後，未使用 Wrapper，六組公開資料完整 golden 比對皆 ALL DATA PASS、Total SPEC Error: 0；每組 4096 筆結果。官方 Execution cycles：tb1／tb2=158224、tb3=270376、tb4=270384、tb5／tb6=414288；僅為 RTL TB 計數，不代表後端效能或面積 |
| `testbed` + `tb0` define | [官方 testbench.v](../00_TESTBED/testbench.v) | 完整非法配置流程，`Total SPEC Error: 0`；不使用 Wrapper |

Wrapper 是包住官方 `testbed` 的測試 module，不是模擬器，也不會強迫 RTL 輸出答案。配置模式在掃描檢查後結束，第一點模式驗證前段後結束；整張影像模式則在 finish 上升時檢查最後一筆已被捕捉，於官方 TB 執行完整 golden 比對前主動結束，因此不能把 Wrapper PASS 當成官方 golden PASS。

完整測試內容與公開案例命令見 [Phase 03 筆記](../../markdown/phase_03_barcode_decoding.md)。以下 SRAM smoke 記錄保留為最初的開發歷程，不代表目前整體只測了 SRAM 啟動。

## 本地功能回歸命令

ADFP server 的上傳、SpyGlass lint、VCS 官方 tb0～tb6 與自製 TB 命令，另見 [Phase 07 Server 驗證指南](../../markdown/phase_07_server_verification.md)。本機功能 PASS 不代表已在課程工具執行。

運算中途 reset／跨模式恢復，在 1151_hw3/01_RTL 執行：

```sh
iverilog -g2012 -Wall -s integrated_reset_tb -o /tmp/test_integrated_reset.vvp \
  ../local_tests/test_barcode_start.v core.v ../sram_4096x8/sram_4096x8.v \
  && vvp /tmp/test_integrated_reset.vvp
```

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

iverilog -g2012 -Wall -s barcode_height_tb -Pbarcode_height_tb.WEIGHT_ONLY=1 \
  -o /tmp/test_weights.vvp local_tests/test_barcode_start.v \
  01_RTL/core.v sram_4096x8/sram_4096x8.v \
  && vvp /tmp/test_weights.vvp

iverilog -g2012 -Wall -s barcode_height_tb -Pbarcode_height_tb.DECODE_ONLY=1 \
  -o /tmp/test_weight_decode.vvp local_tests/test_barcode_start.v \
  01_RTL/core.v sram_4096x8/sram_4096x8.v \
  && vvp /tmp/test_weight_decode.vvp

iverilog -g2012 -Wall -s barcode_height_tb -Pbarcode_height_tb.CONTROL_ONLY=1 \
  -o /tmp/test_weight_control.vvp local_tests/test_barcode_start.v \
  01_RTL/core.v sram_4096x8/sram_4096x8.v \
  && vvp /tmp/test_weight_control.vvp

iverilog -g2012 -Wall -s barcode_height_tb -Pbarcode_height_tb.MULTIPLY_ONLY=1 \
  -o /tmp/test_multiply.vvp local_tests/test_barcode_start.v \
  01_RTL/core.v sram_4096x8/sram_4096x8.v \
  && vvp /tmp/test_multiply.vvp

iverilog -g2012 -Wall -s barcode_height_tb -Pbarcode_height_tb.ACCUMULATE_ONLY=1 \
  -o /tmp/test_accumulate.vvp local_tests/test_barcode_start.v \
  01_RTL/core.v sram_4096x8/sram_4096x8.v \
  && vvp /tmp/test_accumulate.vvp

iverilog -g2012 -Wall -s barcode_height_tb -Pbarcode_height_tb.ROUND_ONLY=1 \
  -o /tmp/test_round_clamp.vvp local_tests/test_barcode_start.v \
  01_RTL/core.v sram_4096x8/sram_4096x8.v \
  && vvp /tmp/test_round_clamp.vvp

iverilog -g2012 -Wall -s barcode_height_tb -Pbarcode_height_tb.CHAIN_ONLY=1 \
  -o /tmp/test_arithmetic_chain.vvp local_tests/test_barcode_start.v \
  01_RTL/core.v sram_4096x8/sram_4096x8.v \
  && vvp /tmp/test_arithmetic_chain.vvp
```

權重專用模式依序跑 K=3／4／5 的 W8，再跑三個 K 的 W4。下表是 W8 圖樣；W4 將每個 byte 的低四位清零後送入，例如第一筆是 `10203040`：

| K | 輸入 words（最高 byte 先存） | 每筆接受後的有效計數 |
| --- | --- | --- |
| 3 | `11223344`、`55667788`、`99AABBCC` | 4、8、9 |
| 4 | `11223344`、`55667788`、`99AABBCC`、`DDEEFF10` | 4、8、12、16 |
| 5 | K=4 的四筆，再接 `21324354`、`65768798`、`A9AABBCC` | 4、8、12、16、20、24、25 |

K=3／5 最後一筆的非零補位資料用來偵測誤寫，不代表官方 TB 會如此送資料。K=4 最後一筆四個 bytes 都有效。每筆接受後比對所有 25 個暫存器，並將有效項目經 RTL `decode_weight` 解讀後對照預期 signed 整數。收完後額外提供的 valid／data 只觀察四拍，ready=0 時不算接受傳輸，不會無限等待額外握手。

`decode_weight` 回傳實際權重乘 128 的 signed 8-bit 整數，已由 `multiply_pixel_weight` 函式呼叫，但尚未接入實際 MAC 資料流。解讀專用模式無需時脈或影像，在時間 0 完成 512 次函式比對；reference 以整數減法、除法與乘法獨立計算。W4 窮舉包含非零低四位以檢查忽略效果，但正式 W4 接收案例均符合低四位為零的規格。

乘法專用模式對所有 0～255 pixel，分別測試 16 種合法 W4 與 256 種 W8 權重，共 69,632 組；另有 7 個定向案例。Reference 直接計算權重整數與完整乘積，不依賴 RTL 解讀函式。回傳值指定到較寬的 integer 再比對，確認負號正確延伸。此模式在時間 0 完成，只證明函式運算正確，不代表乘法已接到 SRAM、累加器或輸出介面。

累加專用模式由 TB 保存 21-bit 回傳值並在下一次呼叫時傳入；獨立 integer reference 比對每次加法。定向序列驗證 `0 -> -12800 -> -16000 -> -9600`、由呼叫者重新從零開始、+1/-1 抵消與零乘積。六種 K/W 各跑全正、全負、正負交錯，共 18 組序列、300 次逐項加法；K5/W8 最大 809625，K5 最小 -816000，均 PASS。

另外窮舉完整 signed 16-bit 輸入 -32768～32767，各搭配目前總和 -783360、-1、0、1、777240，共 327,680 次加法。此額外測試包含實際乘法不會產生的數值，用來檢查整個 16-bit 輸入的 signed 延伸；全部結果仍在 signed 21-bit 範圍內。此模式也在時間 0 結束，不驗證 RTL 暫存器的 reset／enable／空拍控制或 SRAM→MAC 的資料流。

Rounding 專用模式使用整數商與餘數獨立計算 Round（半整數遠離零）及 clamp，reference 不呼叫 RTL 函式，也不使用 RTL 的加 64／右移公式。11 個定向案例涵蓋 `160 -> 1`、`192 -> 2`、`-192 -> 0`、`32575 -> 254`、`32576 -> 255`、`32704 -> 255` 及 21-bit 極值。再窮舉 -1048576～1048575，共 2,097,152 個最終輸出，全數 PASS，在時間 0 結束。

規格第 7 頁指定參考 [MathWorks Round 模式](https://www.mathworks.com/help/fixedpoint/ug/rounding.html)，正負半整數均遠離零，取整後限制至 [0, 255]。目前 RTL 使用 22-bit signed 中間值保護取絕對值與加 64，右移 7 bits；magnitude 非負，因此此處 `>>` 與 `>>>` 等效。測試只觀察 clamp 後的回傳值，負數取整的中間結果未獨立驗收，也尚未驗證函式串接或 SRAM→MAC 資料流。

控制模式在 K=5、W=8 計數 24 時中斷，於 clock edge 之間拉低 reset，確認立即清除控制且不接受待送資料；未使用的權重暫存器不要求清零。接著完整載入新影像，切換為 K=3、W=4 並從零收齊九個新權重。非法 K／非法 W／空影像則在零配置與 finish 後各提供八拍資料，檢查 ready=0、影像／權重保持、零配置保持、沒有額外輸出且 finish 持續為 1。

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