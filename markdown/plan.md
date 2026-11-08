# HW3 開發與驗證計畫

## 1. 目前狀況

本計畫依據作業講義、規格文件及提供的專案檔案整理。採分階段開發，每階段先建立測試，再小幅實作，不一次完成整顆引擎。

初次檢閱時的 baseline：

- `01_RTL/core.v` 只有介面，功能尚未實作，所有輸出也尚未驅動。
- 使用 Icarus 執行官方 `tb0`：編譯成功，但模擬在 500,000 cycles 後 timeout。這符合空骨架的現況，不代表功能正確。
- 本機有 `iverilog`、`vvp`；沒有 VCS、Design Compiler、SpyGlass。
- SRAM 的模擬模型及合成用 `.db`、`.lib` 都有提供。
- 執行腳本先前疑似斷行，確認只是畫面折行，不是檔案問題。

以上是初次檢閱的紀錄，不代表後續開發後的最新結果。每個階段完成時，應更新下方進度及驗證紀錄。

最新狀態（2026-11-08）：Phase 02／03／04 RTL 功能驗證完成。Phase 04 六種 K/W 權重接收、signed Q0.7 解讀、接收中 reset／新影像恢復及非法配置拒收均通過；官方 tb0 完整 RTL 流程重跑，`Total SPEC Error: 0`。公開 tb1～tb6 僅已驗證配置階段，不代表整機卷積通過。下一步是 Phase 05 算術單元；尚未執行卷積，也未驗證合成、gate／SDF 或效能。目前在 `main` 整理 commit／push，不另開 branch 或 PR；Git 寫入操作由使用者執行。

## 2. 作業目標與流程

實作一顆可以合成的單通道卷積硬體引擎，不只是算出答案的行為模型。

```text
接收影像 -> 找條碼 -> 回報 K/W -> 接收權重 -> 卷積 -> 輸出結果 -> finish
```

1. 接收 64×64 灰階影像，每個 pixel 8 bits unsigned，每次輸入四個，共 1024 次接受傳輸。
2. 從 pixel 的 LSB 找出 Code 128-C 條碼，位置不能寫死。
3. 同時用 `o_out_data1`、`o_out_data2` 回報 kernel size 與 weight precision，`o_out_valid1`、`o_out_valid2` 同時拉高一個 cycle。
4. 合法組合是 K ∈ {3, 4, 5}、W ∈ {4, 8}；不合法則回報兩個零，不做卷積，再完成。
5. 合法時接收 K×K 個權重，做 zero-padding 卷積，輸出全部 4096 個結果。
6. 通過合成、時序及 gate-level simulation，且實際使用至少一顆 SRAM。

### 關鍵規格

- 輸入由 testbench 在 negedge 驅動；設計在 posedge 處理資料，輸出應在 posedge 更新。
- 所有輸出須以 active-low asynchronous reset 清為零。
- `i_in_valid` 不得與任一輸出 valid 同時為高。
- 卷積階段的有效輸出 port 不得在同一拍寫相同地址。
- 完成所有輸出後才拉高 `o_exe_finish`。
- Pixel 是 unsigned，weight 是 signed fixed-point，必須明確處理 signedness。
- 每筆 32-bit 輸入的 byte 順序為 `[31:24]`、`[23:16]`、`[15:8]`、`[7:0]`，對應依序四個 pixel 或 weight。
- W4 位於每個 weight byte 的高四位；W8 使用完整 byte。實作時需對照圖示及 pattern 確認解讀。
- K=4 的 padding 不對稱：上／左為 1，下／右為 2；K=3 四邊為 1，K=5 四邊為 2。
- 累加途中不可截斷，最後才 rounding 並 clamp 到 [0, 255]。
- 只使用 worst-case library；合成結果不得含 latch，setup slack 須為非負。
- Gate-level simulation 在 reset 後不得有 timing violation；文件亦要求避免輸出 glitch。

## 3. 檔案導覽

| 檔案／目錄 | 用途與目前注意事項 |
|---|---|
| `01_RTL/core.v` | 主要實作入口，不能改外部介面 |
| `00_TESTBED/testbench.v` | 官方整機驗收，包含送影像、配置檢查、送權重及 golden 比對 |
| `00_TESTBED/PATTERNS/` | 七組影像、六組權重與 golden；用於驗證，不得把答案寫進硬體 |
| `01_RTL/rtl_01.f` | RTL 模擬清單，初始版本只啟用 512×8 SRAM 模型 |
| `01_RTL/01_run` | VCS RTL 模擬命令 |
| `01_RTL/02_lint`、`01_RTL/lint.tcl` | SpyGlass lint 入口及設定 |
| `02_SYN/flist.sv` | 合成設計檔案清單，新增 RTL 模組時須同步維護 |
| `02_SYN/syn.tcl` | 合成、報告與 netlist／SDF 輸出設定 |
| `02_SYN/core_dc.sdc` | 時序限制，初始週期為 5 ns，不代表設計已能達成 |
| `03_GATE/rtl_03.f` | Gate 模擬清單，SRAM 模型初始全部註解，須依使用情況開啟 |
| `03_GATE/03_run` | VCS gate-level 模擬命令 |
| `sram_256x8/`、`sram_512x8/`、`sram_4096x8/` | SRAM 模擬及合成模型；同步 single-port SRAM，CEN／WEN 為低有效 |
| `report.txt` | 最後填入實測 clock period、各 case execution cycles、合成面積及學號 |

## 4. 第一版架構

先做容易理解、可驗證的版本，再優化 Area × Time。

- 一顆 4096×8 SRAM 儲存整張輸入影像。
- 暫存一筆 32-bit 輸入後，分四次寫入 SRAM，以 ready 控制下一筆輸入。
- 使用小型權重暫存器及一組可重用 MAC，逐點產生結果。
- 第一版先使用一個輸出 port 即可，規格沒有要求四個都必須使用。
- 將條碼搜尋、SRAM 存取與 MAC 分開思考。
- 同步 SRAM 在 clock edge 後才提供讀取資料，不能當作送地址後立刻可用的組合式記憶體。
- 正確處理 SRAM latency，估算並實測總 cycles，確認不超過官方 timeout。

完成基礎版後，再根據面積、critical path 與 cycles 的量測結果，評估 banking、line buffer、pipeline 或多個 MAC。

## 5. 分階段開發

每次只做一個可驗證的小步驟。通過當階段門檻後，再進入下一階段。

| 階段 | 實作與理解重點 | 當階段 testbench／通關條件 |
|---|---|---|
| 0. 驗證起點 | 建立獨立的開發用 testbench，保留官方版本 | 先檢查 reset 所有輸出為零；空骨架應明確 FAIL，不能只等 timeout |
| 1. Reset／控制 | 非同步 reset、posedge 更新輸出、基本狀態機 | Reset 不對齊時脈；解除後無 X/Z，尚未處理資料時不得亂輸出 |
| 2. 輸入／SRAM | 四個 byte 的順序、ready、寫入地址、同步讀取延遲 | 用容易辨識的資料讀回比對；測連續輸入、valid 空拍、backpressure、首尾地址 |
| 3. 條碼辨識 | Start C＋兩個資料 symbol＋Stop，共 46 bits；同欄位、完整圖樣連續 10 列，不跨列誤判 | 人造影像測左右上下邊界、不同 byte 對齊、六種配置及非法配置，再跑公開資料的配置階段 |
| 4. 配置／權重 | 一拍配置輸出、合法／非法分流、接收 3/4/7 筆權重 | Invalid 不收權重、不輸出卷積；valid 檢查權重順序、signed 解讀及尾端無效 byte |
| 5. 算術單元 | 先驗證單次乘加、累加位寬、rounding、clamp | 測正負權重、零、半整數、飽和及極值；用 TB reference 計算，不依賴公開 golden |
| 6. 完整卷積 | 地址產生、K=4 padding、SRAM 延遲與控制配合 | 先測單點／單列，再測整張；用 impulse、常數圖、非對稱 kernel 辨別方向與 padding |
| 7. 整機回歸 | 串起完整流程 | 官方 tb0～tb6 全過，再用自製隨機影像、權重與條碼位置交叉驗證 |
| 8. 合成／優化／交付 | 先取得正確 gate baseline，再一次改一個效能因素 | 無 latch、SRAM 保留、setup slack MET、gate 無 timing violation；最後填報告及打包 |

### 階段 0～1 的第一個開發回合

1. 解釋 active-low asynchronous reset 與 posedge output 的硬體意義。
2. 撰寫 reset smoke test，先在目前空骨架上得到明確失敗。
3. 只實作最小 reset／idle 行為，不碰條碼或卷積。
4. 重跑同一個測試，確認所有輸出在 reset 時為零，解除後行為符合當階段定義。
5. 檢視結果或波形，說明本次測試證明了什麼，以及尚未證明什麼。

## 6. Testbench 開發策略

不是把官方測試改寬鬆，讓未完成設計看起來通過。開發用 TB 只驗收目前完成的範圍，並清楚標示尚未測到的功能。

- Driver：在 negedge 送資料；分別測官方 valid/ready 行為與講義的停送情境。
- Monitor：避開 posedge 的 NBA 更新競爭，檢查 valid 重疊、X/Z、同拍地址碰撞及輸出更新時機。
- Scoreboard：按地址比對，不假設輸出順序；追蹤漏寫與寫入次數。
- Reference model：只存在 TB，直接描述數學運算；與 RTL 的逐拍流程保持獨立。
- 階段 timeout：指出卡在載入、解碼或運算；失敗用 `$fatal`，避免只用 `$finish` 讓自動化誤認成功。
- 測試必須能分辨錯誤：例如使用非對稱 kernel 檢查是否誤翻轉權重，不能只測對稱 kernel。
- 早期 RTL 測試可讀取內部狀態協助定位問題，但最終驗收應以外部介面為準。

### 官方 testbench 的已知檢查範圍與缺口

- 已包含配置檢查、輸入／輸出 valid 重疊檢查、同拍輸出地址碰撞及最終 golden 比對。
- 沒有完整涵蓋 reset、輸出是否只在上升緣改變，以及 invalid 後是否產生多餘輸出；開發 TB 要補足。
- 會印出寫入次數，但沒有直接用寫入次數作為通過條件；開發 TB 要追蹤地址覆蓋與寫入行為。
- `send_word` 會保持 valid／data，並在 posedge 等待 ready；與講義「ready 低就停送」的描述不完全相同，兩種情境都需要理解及測試。
- 不要把官方 TB 的取樣競爭或漏檢行為當成硬體可以依賴的規格。

## 7. 執行與驗證環境

早期功能測試使用本機 Icarus。以下是在 `01_RTL/` 執行官方 `tb0` 的 baseline 命令：

```sh
iverilog -g2012 -s testbed -Dtb0 -o /tmp/cvsd_hw3_baseline_tb0.vvp -f rtl_01.f
vvp /tmp/cvsd_hw3_baseline_tb0.vvp
```

開發用 TB 建立後，應有自己的 top／檔案清單或明確命令，避免與官方 `testbed` 混用。

- RTL 功能確認：本機 Icarus，之後也要在課程 VCS 環境回歸。
- Lint：課程 SpyGlass 環境。
- 合成：課程 Design Compiler 環境，使用 worst-case library。
- Gate-level：課程 VCS 環境，使用實際 netlist、SDF、標準元件及 SRAM 模型。
- 本機功能模擬不能取代合成與含 SDF 的時序驗證。

## 8. 效能與交付

- 正確性優先；性能分數只有全部測試通過才計入。
- 評估指標為 Area × Time，越小越好。
- Time 使用 tb1、tb2、tb3、tb5 的執行時間總和，排除影像載入。
- 每次優化只改一項，重新跑功能回歸，記錄 area、clock period、cycles，確認乘積是否改善。
- 最終確認合成報告內 SRAM macro 未被移除，無 latch，setup slack MET。
- Gate-level 全部公開 case 通過，reset 後無 timing violation，並完成自製案例回歸。
- `report.txt` 填入實測值，不填推估為已驗證的數字。
- 提交目錄使用小寫學號命名為 `studentID_hw3`，包含規定的 RTL、合成設定、netlist／SDF／DDC、報告及 gate 檔案清單。
- 壓縮檔命名為 `cvsd_hw3_vk.tar`，提交前確認解壓後可依規定路徑執行。

## 9. 進度與驗證紀錄

- [ ] 階段 0：建立開發 TB，重現 reset 測試失敗。
- [x] 階段 1：Reset／idle smoke test 通過。
- [x] 階段 2：輸入握手與 SRAM 讀回測試通過。
- [x] 階段 3：條碼位置、配置及非法案例測試通過。
- [x] 階段 4：配置輸出與權重載入測試通過（六種 K/W 接收、signed 解讀、接收中 reset／恢復及非法配置拒收通過）。
- [ ] 階段 5：算術單元 reference 比對通過。
- [ ] 階段 6：完整卷積的 directed tests 通過。
- [ ] 階段 7：官方及自製整機回歸通過。
- [ ] 階段 8：合成、gate、效能評估與提交檢查完成。

每個開發回合遵循：解釋硬體 → 寫測試 → 小幅實作 → 看結果／波形 → 確認通關。紀錄測試命令、結果、尚未驗證的範圍，以及下一個小步驟。

### Phase 02 完成紀錄（2026-11-07）

- 本機 `loader_tb` 在 92207 ns 正常結束：完整載入與讀回 4096 個像素，並驗證 4096 筆內部像素地址／LSB 對齊、valid 時序與最後停止。
- 詳細說明與驗證命令見 [Phase 02 筆記](phase_02_image_loading_and_sram_readback.md)。
- Phase 02 完成當時尚未完成條碼解碼及官方 `tb0`；後續結果見下方 Phase 03 紀錄。合成及 gate-level timing 仍未驗證。
- Phase 02 已整合至 `main`；目前改為直接在 `main` 整理 commit／push，不另開 branch 或 PR。

### Phase 03 完成紀錄（2026-11-08）

- 完成 46-bit 單列候選、六種合法模式篩選、單組連續 10 列追蹤及單次外部 K/W 配置輸出。
- 搜尋結束會等像素／候選管線處理完；沒有合法結果時輸出 K/W=0/0 並 finish。
- 22 個本地高度／配置案例、單列辨識及 Phase 02 loader 回歸通過。
- 官方 `tb0` 完整 RTL 模擬通過，`Total SPEC Error: 0`。
- 公開 `tb1`～`tb6` 的配置階段通過，包含單拍 valid、不重複輸出，以及掃描結束後不提早 finish。此結果不代表權重或卷積整機通過。
- 詳細說明與重跑命令見 [Phase 03 筆記](phase_03_barcode_decoding.md)。
- 下一步為 Phase 04 權重接收；合成、gate-level timing 與效能仍未驗證。使用者自行在 `main` commit／push，本次不另開 branch 或 PR。

### Phase 04 第一個驗證回合（2026-11-08，未完成）

- RTL 已加入最多 25 個原始權重 byte 暫存器，依 K 接收 9／16／25 個有效 bytes；尚未實作 signed fixed-point 解讀。
- 沿用 `barcode_height_tb`，設定 `WEIGHT_ONLY=1` 只執行 K=3、W=8 權重案例，未修改官方 TB 或 RTL。
- 輸入 `11223344`、`55667788`、`99AABBCC`，逐筆驗證計數 4／8／9，以及權重 0～8 依序為 `11`～`99`；尾端 `AA/BB/CC` 不得寫入其餘暫存器。
- valid 空拍、收齊後 ready=0 且不接受額外資料、權重階段不輸出／不 finish、4096-byte 影像 SRAM 保持完整與非同步控制 reset 均通過。模擬於 92382 ns 結束。
- 詳細重跑命令見 [本地測試筆記](../1151_hw3/local_tests/README.md)。未使用的權重暫存器不要求 reset 清零，測試比對接收前後是否保持相同。
- 下一小步為 K=4／5 的有效數量與尾端測試，再補 W4／W8 signed 解讀及接收中 reset／非法配置拒收；尚未驗收卷積或合成／gate timing。

### Phase 04 第二個驗證回合（2026-11-08，未完成）

- 擴充同一個 `WEIGHT_ONLY=1` 模式，依序執行 K=3／4／5，全部使用 W=8；本回合未修改 RTL 或官方 TB。
- K=4 四筆輸入後計數為 4／8／12／16，最後一筆 `DDEEFF10` 四個 bytes 均保存。
- K=5 七筆輸入後計數為 4／8／12／16／20／24／25，最後一筆 `A9AABBCC` 只保存 `A9`。每筆接受後比對所有 25 個暫存器，包含尚未寫入或未使用項目的資料保持。
- 三個 K 案例均通過 valid 空拍、收齊後 ready=0 且拒收多餘資料、影像 SRAM 保持完整及控制 reset 檢查；模擬於 277192 ns 結束。
- 下一步為 W4 接收與 W4／W8 signed fixed-point 解讀；接收中 reset／非法配置拒收與卷積仍待驗證，不將 Phase 04 勾為完成。

### Phase 04 第三個驗證回合（2026-11-08，未完成）

- `core.v` 新增 `decode_weight(raw_byte, precision)`，回傳 signed 8-bit Q0.7 整數，即實際權重乘 128。W4 使用高四位並在低四位補零，W8 使用完整 byte；未支援的 precision 回傳零。
- 保留原始權重暫存器與接收流程，不做除法、不提前右移，也未新增 MAC 控制或索引。函式目前由 TB 呼叫，後續 MAC 讀權重時再整合使用。
- `DECODE_ONLY=1` 模式以獨立整數 reference 驗證 W4／W8 各 256 個 byte 圖樣，涵蓋正負數、零、極值與 signed 延伸。W4 非零低四位僅屬函式遮罩測試，不表示正常輸入允許非零低四位。
- `WEIGHT_ONLY=1` 擴充為六種 K/W 配置；W4 送入資料的低四位均為零。逐筆確認原始資料與 signed 解讀、9／16／25 有效權重、valid 空拍、尾端補位、收齊後拒收與影像保持，六組 PASS，於 554382 ns 結束。
- 測試命令見 [本地測試筆記](../1151_hw3/local_tests/README.md)。尚需補接收中 reset／非法配置拒收；乘法、累加、rounding、clamp 與卷積未驗證。

### Phase 04 完成紀錄（2026-11-08）

- 新增 `CONTROL_ONLY=1` 模式，沿用現有 TB；本回合未修改 RTL 或官方 TB。
- K=5、W=8 收到 24／25 個有效權重時，於非 clock edge 拉低 reset，保持待送 valid；計數、loaded、ready、配置與影像控制立即清零，reset 期間不得接受資料，權重暫存器保持原值。
- Reset 後重新載入不同位置的 K=3、W=4 影像，確認新配置只送一次，再從計數零收齊九個新權重，驗證 signed 解讀與資料保持，不延續中斷前的 K/W 或計數。
- 非法 K、非法 W、空影像各回報一次 K/W=0/0 並 finish；完成後刻意提供八拍 valid／不同資料，確認 ready=0、不收權重、不改寫影像／權重、不重送配置或卷積輸出，finish 持續為 1。
- 控制測試於 461740 ns 通過。官方 `tb0` 完整 RTL 流程重跑，於 46130 ns 通過，`Total SPEC Error: 0`。
- 結合六種 K/W 接收與 512 個 signed 解讀案例，Phase 04 RTL 階段完成。下一步是 Phase 05 unsigned pixel × signed weight 的乘法、累加位寬、rounding 與 clamp；`decode_weight` 尚待接入 MAC。合成、gate／SDF、公開合法案例的整機卷積仍未驗證。