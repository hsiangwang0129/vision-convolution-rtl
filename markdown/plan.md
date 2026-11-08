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

最新狀態（2026-11-08）：Phase 02／03／04 RTL 功能驗證完成。Phase 04 六種 K/W 權重接收、signed Q0.7 解讀、接收中 reset／新影像恢復及非法配置拒收均通過；官方 tb0 完整 RTL 流程重跑，`Total SPEC Error: 0`。Phase 05 算術單元驗證完成：單次乘法函式通過 69,632 組合法輸入與 7 個定向案例，21-bit signed 累加函式通過逐次加總、18 組 K/W 序列與 327,680 次額外加法；rounding／clamp 通過完整 signed 21-bit 範圍的 2,097,152 個最終輸出。六種 K/W × 半整數／零／抵消／負值／飽和的 30 組串接、500 項乘積／累加與最終輸出比對全數 PASS。SRAM 取 pixel、padding、clocked MAC 與完整卷積尚未實作／驗證，屬 Phase 06。公開 tb1～tb6 僅已驗證配置階段，不代表整機卷積通過；尚未驗證合成、gate／SDF 或效能。Git 寫入操作由使用者執行，目前不另開 branch 或 PR。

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
- [x] 階段 5：算術單元 reference 比對通過。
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

### Phase 05 第一個驗證回合（2026-11-08，未完成）

- 使用者填入 `multiply_pixel_weight`：pixel 最高位補一個零，成為 9-bit signed 正整數，權重經 `decode_weight` 解讀後相乘，回傳 signed 16-bit 完整乘積，不提前除以 128。
- 新增既有 TB 的 `MULTIPLY_ONLY=1` 模式，本回合未修改使用者 RTL。Reference 以整數算出二補數與 W4 的尺度，不呼叫 RTL 的 `decode_weight` 取得預期答案。
- 窮舉 256 個 pixel 與 16 種合法 W4 權重，共 4,096 組；256 個 pixel 與 256 種 W8 權重，共 65,536 組，全部 PASS。W4 低四位均為零。
- 另有 7 個定向案例，包含 pixel=128／255、零、正負極值，及練習題 `200*C0(W4)=-12800`、`200*F0(W4)=-3200`；16-bit 乘積邊界為 -32640～32385，通過 signed 延伸與完整乘積比對。
- 此為無需時脈的函式單元測試，在模擬時間 0 結束；未驗證 SRAM→乘法的資料流、MAC 控制、累加、rounding、clamp 或卷積。階段 5 保持未完成，下一小步為累加位寬與逐次累加。
- 重跑命令見 [本地測試筆記](../1151_hw3/local_tests/README.md)。

### Phase 05 第二個驗證回合（2026-11-08，未完成）

- 使用者推導 signed 16-bit 乘積累加最多 25 項，需額外 `ceil(log2(25))=5` bits，最小總和 -816000、最大 809625，以 signed 21-bit 表示；Verilog 宣告為 `[20:0]`。
- 使用者填入 `accumulate_product`，複製 `product[15]` 五次以 signed 延伸到 21 bits，再與傳入的 `current_sum` 相加。本回合只新增既有 TB 的 `ACCUMULATE_ONLY=1` 模式，未修改使用者 RTL。
- TB 保存實際回傳值作為下一次輸入，並以獨立 integer reference 比對每一步；練習序列得到 -12800、-16000、-9600，另測由呼叫者重新從零開始、+1/-1 抵消與零乘積。
- K=3／4／5、W=4／8 各跑全正、全負與正負交錯，共 18 組序列、300 次逐項加法，全部 PASS；25 項極值 -816000／809625 不溢位。
- 完整 signed 16-bit 輸入搭配五種目前總和，共 327,680 次額外加法，全數 PASS。包含實際 pixel×weight 不會產生的輸入值，用來擴大檢查 signed 延伸，沒有要求超過 21-bit 的結果。
- 測試在時間 0 完成；函式不負責保存跨 clock 的 sum。本回合未驗證 RTL 累加暫存器的 reset／enable／空拍、新輸出控制，或 SRAM→MAC 資料流。Rounding、clamp、卷積仍待實作，階段 5 保持未完成。
- 重跑命令見 [本地測試筆記](../1151_hw3/local_tests/README.md)。

### Phase 05 第三個驗證回合（2026-11-08，未完成）

- 使用者填入 `round_and_clamp`，以 signed 22-bit 中間值取得絕對值，加 64 並右移 7 bits，恢復正負號後 clamp 至 [0, 255]。貼文最初為右移 5 bits，但實際執行時檔案已改為 `>> 7`；本回合未修改使用者 RTL。
- 新增既有 TB 的 `ROUND_ONLY=1` 模式，reference 以整數商、餘數與符號獨立計算，不使用 RTL 解讀／rounding 函式取得答案。
- 原始規格第 7 頁指定 MathWorks Round 模式，半整數遠離零：+1.5 取 +2，-1.5 取 -2；取整後才 clamp。非負 magnitude 的 `>> 7` 與 `>>> 7` 等效。
- 11 個定向案例涵蓋半整數、零、負數 clamp、254／255／256 附近與完整 21-bit 極值，再窮舉 -1048576～1048575，共 2,097,152 個最終輸出，全數 PASS。
- 此模式在時間 0 完成；測試觀察的是 clamp 後的最終輸出，不獨立驗收負數取整的中間值。各算術函式單測已通過，下一小步是串接乘法→累加→rounding／clamp，與單一卷積結果的 reference 比對；之後才接入 SRAM 與 clocked MAC。
- 尚未驗證函式串接、真實資料流、RTL 累加暫存器控制、整機卷積或合成／gate／SDF，階段 5 保持未完成。
- 重跑命令見 [本地測試筆記](../1151_hw3/local_tests/README.md)。

### Phase 05 第四個驗證回合（2026-11-08，未完成）

- 新增 `CHAIN_ONLY=1` 與 `check_arithmetic_chain` 教學框架；使用者先填乘法呼叫，再依要求補完累加及最後 rounding／clamp 呼叫。本回合未修改 RTL。
- K3/W4 固定九項：前三個 pixel 為 1、3、2，raw weight 為 40、40、C0，其餘六項為零。RTL 乘積 64、192、-128，累加值 64、256、128；最終總和 128、輸出 1，全數與獨立 reference 相同，PASS。
- Actual 路徑呼叫 core 的三個函式；reference 由原始輸入，以 integer 權重解讀、乘加及商／餘數取整自行計算，不借用 RTL 的乘積或總和。測試列印兩邊數值並逐項比對。
- 此測試仍在時間 0 完成，不從 SRAM 取 pixel，不驗證影像位置、padding 或 clocked MAC。其他五種 K/W 串接案例與跨模式的半整數／飽和案例待補，Phase 05 尚未完成。
- 重跑命令見 [本地測試筆記](../1151_hw3/local_tests/README.md)。

### Phase 05 第五個開發回合（2026-11-08，教學框架待填）

- 使用者確認 K3/K4/K5 的項目數 9/16/25 與最後 index 8/15/24；W4 的 pixel=4、raw weight=10，W8 的 pixel=64、raw weight=01，最後乘積均為 64。誤用 W4 解讀 01 則得到零，能辨別 precision 傳錯。
- `check_arithmetic_chain` 改成接收 kernel_size、precision，陣列可容納 25 項；reference 已支援 W4/W8，沿用先前正確的乘法、累加與最後取整呼叫。CHAIN_ONLY 已準備六種 K/W 的呼叫。
- 留下 term_count、last_index、arithmetic_precision 三處有 guard 的占位值，供使用者填運算式；本回合未修改 RTL。
- 新資料包含非零最後一項，填完後每組預期 sum=192、output=2，可抓出只跑九項、漏算最後一項或固定使用 W4 的錯誤。
- 骨架編譯通過，執行在 TODO 1 的 guard 明確 FAIL；六組尚未驗證通過，不能沿用先前單組 PASS 當作現版本已完成。Phase 05 保持未完成，零／負值／飽和的串接案例仍待補。

### Phase 05 第五個開發回合驗證結果（2026-11-08）

- 使用者完成三處賦值：term_count=kernel_size*kernel_size、last_index=term_count-1、arithmetic_precision=precision。本次未修改使用者的 TB 或 RTL。
- 重跑 CHAIN_ONLY，K3/K4/K5 × W4/W8 六組全數 PASS；9/16/25 項合計 100 次乘積／累加比對，六個最終輸出皆與獨立 reference 相同，sum=192、output=2。
- 各組最後有效項目的乘積皆為 64；W8 使用 raw weight=01，確認低 nibble 沒有被 W4 解讀清掉，並涵蓋 1.5 取整為 2。
- 測試仍在時間 0 完成，不驗收 SRAM／padding／clocked MAC；零／負值／飽和的串接案例仍待補，Phase 05 保持未完成。

### Phase 05 第六個開發回合（2026-11-08，算術單元驗證完成）

- 依使用者要求直接補完測試，未修改 RTL，也未開始 Phase 06。沿用 check_arithmetic_chain 的原始輸入 reference，新增 pattern 參數及六種 K/W × 五種 pattern 的 runner。
- 保留 sum=192、output=2 的半整數案例，新增零 pixel／零 weight、首尾 +16320/-16320 抵消、全負極值及全正飽和。每次呼叫重新將 running_sum 與 reference_sum 清零。
- CHAIN_ONLY 重跑 30 組全數 PASS，共 500 項乘積／累加比對及 30 個最終輸出；負值總和為 -293760/-522240/-816000，最終 clamp 為 0；W4 正值總和為 257040/456960/714000，W8 為 291465/518160/809625，最終 clamp 為 255。
- 每項累加值都與 integer reference 比對，不能只因最終 clamp 正確就忽略溢位或途中截斷。負值測試比對最終 clamp 輸出，並未獨立觀測 rounding 函式內的負值取整中間量。
- 既有乘法／累加／rounding 全範圍單元測試已通過，本回合補齊串接門檻，階段 5 勾選完成。所有算術串接仍在時間 0 完成；Phase 06 的 SRAM latency、padding、clocked MAC 及卷積，以及後續合成／gate／效能均未驗收。