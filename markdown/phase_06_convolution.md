# Phase 06: Convolution

## POINT／Tap 串接專題

重要觀念獨立整理於 [POINT、Tap、Reader 與 MAC 完整串接筆記](phase_06_point_tap_pipeline.md)，包含每項啟動條件的意義、輸出座標如何決定來源地址、K=3 九項取樣、pending／reader／MAC 握手，以及結果輸出與下一點啟動的逐拍時序。

## 最新狀態（2026-11-09）

Phase 05 算術函式與串接驗證完成。Phase 06 從來源座標與 zero-padding 開始，維持「說明 → 填空確認 → 程式框架 → 測試驗證」的開發流程。

`source_pixel_location`、reader、MAC、pending、tap walk 與 SRAM 交接先前已 PASS。六處 POINT 完成並修正後，public_image_walk_tb 的六模式整張影像獨立驗證，以及官方 testbed 的 tb0～tb6 完整 golden 比對，皆已 PASS。新增 integrated_reset_tb 亦 PASS：三種中斷時機、六組跨模式重新載入、24576 筆恢復後 golden 結果，每輪完成後維持 20 拍 DONE 閒置。前文 X 框架、編譯錯誤與測試等待上限失敗保留為開發歷史。本機功能驗證不代表所有中斷相位／隱藏測資或課程 VCS 回歸已驗收；合成、gate／SDF、面積效能仍未執行。

## 第一小步：理解 src_row 與 src_col

座標統一寫成 `(row, col)`：row 是上下位置，col 是左右位置。不要將 row/col 與一般使用的 x/y 混用。

- `output_row`、`output_col`：本次要產生結果的輸出位置，範圍 0～63。
- `kernel_row`、`kernel_col`：取樣視窗內的位置，範圍 0～K-1。
- `pad_top`、`pad_left`：視窗需要往輸出位置上方、左方延伸的格數。
- `src_row`、`src_col`：這一項實際對應的來源影像座標；也就是先前說明中的 `source_row`、`source_col`。

### 不背公式的推導

把 kernel 想成覆蓋在影像上的 K×K 取樣視窗。先找到視窗左上角，再走到視窗內指定的位置。

```text
視窗左上角 row = output_row - pad_top
視窗左上角 col = output_col - pad_left

來源 row = 視窗左上角 row + kernel_row
來源 col = 視窗左上角 col + kernel_col
```

合起來就是：

```text
src_row = (output_row - pad_top)  + kernel_row
src_col = (output_col - pad_left) + kernel_col
```

也可以把加減順序寫成：

```text
src_row = output_row + kernel_row - pad_top
src_col = output_col + kernel_col - pad_left
```

記住「先找視窗左上角，再加上視窗內的位置」，不是只記一串加減號。

### K3 的視窗例子

K3 的上／左 padding 都是 1。輸出位置 `(4,4)` 的視窗左上角是 `(3,3)`：

```text
                  影像 col
               3       4       5
影像 row 3   (3,3)   (3,4)   (3,5)
影像 row 4   (4,3)   (4,4)   (4,5)
影像 row 5   (5,3)   (5,4)   (5,5)
                       ↑
                   輸出對齊位置
```

視窗內位置 `(0,0)` 取影像 `(3,3)`；位置 `(2,1)` 從左上角往下走 2、往右走 1，取影像 `(5,4)`。

padding 使用減法，是因為視窗需要向上、向左延伸。輸出在 `(0,0)` 時，K3 視窗左上角是 `(-1,-1)`；影像外的位置使用零，不是把整個視窗向右下移。

### K4 不需要另一套公式

本作業的 padding：

| K | 上／左 | 下／右 | 視窗相對輸出位置的偏移 |
| --- | --- | --- | --- |
| 3 | 1 | 1 | -1, 0, +1 |
| 4 | 1 | 2 | -1, 0, +1, +2 |
| 5 | 2 | 2 | -2, -1, 0, +1, +2 |

K4 的視窗 index 為 0、1、2、3，每個 index 減去上／左 padding 1，就得到 -1、0、+1、+2。這自然形成上／左 1 格、下／右 2 格，不需要把偶數 kernel 硬套成對稱 padding。

## 已確認的三個例子

| K | 輸出位置 | 視窗內位置 | 來源座標推導 | src_row, src_col | 處理 |
| --- | --- | --- | --- | --- | --- |
| 3 | (0,0) | (0,0) | 0+0-1, 0+0-1 | (-1,-1) | 越界，使用零 |
| 4 | (0,0) | (2,3) | 0+2-1, 0+3-1 | (1,2) | 影像內，SRAM 地址 66 |
| 5 | (63,63) | (4,4) | 63+4-2, 63+4-2 | (65,65) | 越界，使用零 |

使用者已正確算出三組來源座標。影像內的地址使用 row-major 順序：

```text
address = src_row * 64 + src_col
(1,2) 的地址 = 1 * 64 + 2 = 66
```

## 下一小步：signed 座標與越界判斷

座標產生分成三件事：

1. 使用能保留負數的 signed 中間值計算 `src_row/src_col`。
2. 判斷兩個座標是否都在 0～63。
3. 只有影像內的座標才轉成 12-bit SRAM 地址；越界項的 pixel 為零，不發出該項的有效影像讀取。

合法 K 與視窗 index 下，來源座標範圍為 -2～65。不能只用 6-bit unsigned 保存來源座標：-1 會截成 63，65 會截成 1，讓 padding 錯誤地讀到另一個影像位置。

原始 output row/col 仍是 unsigned。轉成 signed 中間值時，必須先補高位零，不能直接對 6-bit 的 output row/col 使用 `$signed`；否則 63 的 bit pattern `111111` 會被解讀為 -1。

下一輪先確認 signed 型別、完整越界條件與 12-bit 地址排列，再提供核心運算待填的框架。來源座標／地址測試由助手完成，SRAM latency 與 clocked MAC 留在之後的小步驟。

## 不需要保存所有來源地址

每次用輸出位置與視窗內位置，當下計算這一項的座標／地址；同一套計算電路重複使用，不預先保存所有位置的地址。

`reg` 是 Verilog 的變數宣告，不表示一定會合成成跨 clock 的暫存器。完整賦值的組合邏輯或純計算函式可以使用 reg 作為中間值；之後同步 SRAM 的未完成讀取才可能需要跨 clock 保存對應的視窗項目資訊。

## 第二小步：來源位置函式框架（2026-11-09）

使用者已確認 `src_row/src_col` 使用 signed 8 bits。越界判斷的上限已從 64 修正成 63：64 個位置的 index 為 0～63。影像內的地址為 `{src_row[5:0], src_col[5:0]}`，高六位 row、低六位 col，等價於 row*64+col。

### 介面與範圍

框架在 [core.v](../1151_hw3/01_RTL/core.v) 的 `source_pixel_location`：

```text
輸入：output_row, output_col, kernel_size, kernel_row, kernel_col
回傳：[12]   = inside_image
            [11:0] = source_addr
```

這個函式只計算位置，不存 pixel，不發出 SRAM 交易，也不更新 MAC。回傳的 bit 12 是影像內旗標，不是 clocked valid pulse。

- 原始 output row/col 先補兩個高位零，再轉 signed 8 bits；kernel row/col 先補五個高位零再轉 signed 8 bits。
- K3/K4 的上／左 padding 為 signed 1，K5 為 signed 2。
- 四處 TODO：計算 src_row、計算 src_col、完整影像內判斷，以及影像內的地址拼接。
- TODO 運算應使用已準備的 `output_row_signed`、`output_col_signed`、`kernel_row_signed`、`kernel_col_signed`、`pad_signed`，避免混入 unsigned 運算。
- padding 或不支援的 K／視窗 index 回傳旗標 0、地址 0。地址 0 本身不是 padding 標記，因為影像 `(0,0)` 也是合法地址 0；必須看 bit 12。
- 四處 X 是刻意的待填占位值，不是完成版硬體應保留的邏輯。

### 本地驗證

[test_barcode_start.v](../1151_hw3/local_tests/test_barcode_start.v) 已新增 `LOCATION_ONLY=1`，只呼叫來源位置函式，使用原始輸入的 integer reference，不從 DUT 的中間值計算答案。

- 八個定向案例：先前的三個例子、合法地址 4095、單一 row／col 為負，以及單一 row／col 剛好為 64。
- K3/K4/K5 的全部 4096 個輸出位置與各自 9/16/25 個視窗位置，共 204800 組合法輸入。
- 253 個不支援的 K 值，以及六個視窗 row／col 等於 K 的非法 index，要求回傳 0。
- 比對完整 13-bit 結果，涵蓋影像內旗標及有效地址；不宣稱直接觀測函式內負座標的數值。

在 `1151_hw3` 目錄執行：

```sh
iverilog -g2012 -Wall -s barcode_height_tb \
    -Pbarcode_height_tb.LOCATION_ONLY=1 \
    -o /tmp/test_source_locations.vvp \
    local_tests/test_barcode_start.v 01_RTL/core.v sram_4096x8/sram_4096x8.v \
    && vvp /tmp/test_source_locations.vvp
```

建立骨架時編譯成功，執行在第一組 K3 左上角案例明確 FAIL：expected inside=0、addr=0，actual inside=X、addr=0。這是當時 TODO 未填的預期狀態，不是下方完成版的驗證結果。

### 完成版驗證結果（2026-11-09）

- 使用者完成來源座標公式及地址拼接。首次填寫時，上限使用 `< 63`，導致來源 `(63,63)` 被當成 padding；測試要求 inside=1、addr=4095，當時實際回傳 inside=0、addr=0。
- 使用者將 row／col 上限改成 `<= 63`，重跑八個定向案例、204800 組合法位置、253 個不支援的 K 值及六個非法視窗 index，全數 PASS。本次驗證未修改使用者 RTL。
- `src_row/src_col` 各是一個 signed 8-bit 數值，`[5:0]` 是取低六個 bits，不是多元素 array。影像內才取低六位，並用 `{row_bits, col_bits}` 把二維座標編成 row*64+col 的單一 12-bit 地址。
- 中間 signed 座標用來保留負數並判斷越界，不是將負數恢復成正數。影像外項目用零；只有合法來源座標才編成地址。
- 函式回傳 `{inside_image, source_addr}`：bit 12 決定後續應讀影像還是使用 padding，低十二位提供本次地址。合法影像 `(0,0)` 是 `{1, 12'd0}`，padding 是 `{0, 12'd0}`，不能只用地址零判斷 padding。
- `inside_image` 是位置合法旗標，不表示同步 SRAM 的 Q 已更新。下一小步處理地址送出、讀取資料回來與資料擷取的 clock 時序，尚未新增此控制 RTL。

## 第三小步：單筆 SRAM reader 框架（2026-11-09）

### 已確認的控制與時序

- CEN 低有效：CEN=0 啟用 SRAM，CEN=1 停用。
- WEN 低有效寫入：WEN=0 是寫入；讀取必須 CEN=0、WEN=1。使用者首次回答 WEN=0，已說明並修正。
- 地址／控制在上升沿 N 前穩定時，SRAM 在 N 接受讀取，Q 在 N 後更新；RTL 暫存器在 N+1 擷取這次資料。使用者已正確回答 N+1。
- 來源在 padding 時，pixel 使用 0，不讀該位置的 SRAM，不使用 SRAM 留著的舊 Q。

### 這一步的實作邊界

在 [core.v](../1151_hw3/01_RTL/core.v) 的 core module 後新增獨立 `source_pixel_reader` module，不修改 core 的外部介面或既有 SRAM mux。先用 TB 的獨立 SRAM 驗證 reader，之後再接回同一顆影像 SRAM；這不代表完成版需要額外 SRAM。

建立獨立 reader 的這個階段，core 尚未 instantiate 此 reader，也沒有請求來源。當時的框架／測試只處理單筆讀取，不做來源座標計算、權重配對、乘加、卷積或合成驗收。第五小步才實例化 reader 並接 MAC 回應，但正式 SRAM 控制仍未交給 reader。

### 介面

- 請求：`i_request_valid` 與 `o_request_ready` 在上升沿同時為 1 才接受；`i_inside_image`、`i_source_addr` 是該次請求的資訊。
- SRAM：`o_sram_cen`、`o_sram_wen`、`o_sram_addr` 提供讀取控制與地址，`i_sram_q` 是 SRAM 回傳的 8-bit pixel。
- 回應：`o_pixel_valid` 是一拍 pulse；有效時 `o_pixel_data` 是該次 pixel，idle 時資料保持。此簡單版本假設消費端能接受回應，沒有回應 backpressure。
- 一次只有一筆未完成請求；busy 時 ready=0，不接受新請求。真實請求端須維持尚未被接受的 valid／資料，不能在 ready=0 時把它當成已送出。

### 三個 clock 時間點

| 時間點 | 狀態／動作 |
| --- | --- |
| 上升沿 E0 | IDLE 接受請求，鎖住 i_source_addr，之後進入 READ |
| E0 後至 E1 前 | 已鎖住的地址穩定，READ 啟用 SRAM 讀取 |
| 上升沿 E1 | SRAM 接受讀取；reader 之後進入 CAPTURE，停用新的讀取 |
| E1 後至 E2 前 | SRAM Q 已對應這次地址 |
| 上升沿 E2 | CAPTURE 擷取 Q，產生 pixel_valid，回到 IDLE |

先前的 N 對應此表的 E1，N+1 對應 E2。E0 接受的是 reader 請求，不是 SRAM 讀取；不能因為 E0 已把地址寫進 reg，就宣稱 SRAM 在 E0 同時讀到新地址。

padding 請求不需要 READ／CAPTURE：在 IDLE 接受的上升沿就回傳 pixel=0、valid=1，保持 IDLE。消費端應看 pixel_valid，不把兩種路徑硬當成相同固定延遲。

### 四處待填核心

1. `o_sram_cen`：reset 解除且 state 是 READ 時啟用，其他時間停用；注意低有效。
2. `o_sram_wen`：reader 永遠不寫 SRAM，選擇固定的非寫入值。
3. padding 分支的 `o_pixel_data`：提供 padding pixel。
4. CAPTURE 分支的 `o_pixel_data`：擷取 SRAM 回傳資料。

state 轉換、地址鎖存、ready／valid 及非同步 reset 已提供；X 是刻意保留的占位值，填完後不應保留。

### 測試與目前結果

[test_loader.v](../1151_hw3/local_tests/test_loader.v) 新增獨立 top `pixel_reader_tb`，既有 loader_tb 不變。

- TB 透過真正的 SRAM 寫入介面準備 4096 個 pixel，再由 reader 讀取；不以假 Q 取代 SRAM 模型。
- 準備全部 4096 地址的讀回比對，以及地址 0／66、padding、busy 時變更請求輸入、idle 空拍與 valid 單拍檢查。
- reader 接受請求後，TB 故意改變即時地址與 inside 輸入，確認 reader 使用已鎖住的原地址，且 busy 期間不接受新請求。
- 準備 SRAM 接受前／接受後的非同步 reset 中斷，確認不回傳取消的 pixel、新請求可恢復且 SRAM 內容不受破壞。

在 `1151_hw3` 目錄執行：

```sh
iverilog -g2012 -Wall -s pixel_reader_tb \
    -o /tmp/test_pixel_reader.vvp \
    local_tests/test_loader.v 01_RTL/core.v sram_4096x8/sram_4096x8.v \
    && vvp /tmp/test_pixel_reader.vvp
```

建立骨架時能編譯，但 CEN/WEN 是 X，因此在 2ns 的 reset 檢查明確 FAIL。這是當時 TODO 尚未填的歷史結果，不代表下方完成版的狀態。

### reader 完成版驗證結果（2026-11-09）

- 使用者完成 CEN=`!(i_rst_n && state == READ)`、WEN=1、padding pixel=0、CAPTURE 擷取 i_sram_q。本次驗證未修改使用者 RTL。
- 重跑 pixel_reader_tb 全數 PASS：4096 個地址讀回、延遲擷取、busy 時地址與 inside 輸入變動不影響已接受的請求、idle 空拍、padding，以及 SRAM 接受前／接受後的非同步 reset 中斷與恢復。
- 最後逐地址確認 SRAM 內容保持。測試在 205107ns 結束，不是整機卷積 execution time，也不是評分使用的 Time。
- 一筆請求在 E0 接受、E1 交給 SRAM、E2 回傳 pixel，延遲為兩個 clock period。由此非重疊 FSM 推導，下一筆影像內請求最早在 E3 接受，最小接受間隔為三個 clock period；目前 TB 有刻意的 idle 空拍，不能將整段 TB 時間當成最快吞吐量。
- 原始作業規格的效能占 30%，指標是 Area*Time，非 Cycle+Area；Time 合計 tb1/tb2/tb3/tb5 排除影像載入後的模擬時間，全部測試通過才計效能分數。後續優化須同時量測 cycles、clock period 與 area，不能只減少 state 數量就宣稱評分改善。

## 第四小步：單點乘加的權重配對

reader 只取得一項 pixel，沒有乘法／累加。單個輸出需要 K*K 項 pixel 與各自對應的 weight，最後才 round/clamp。這一步先確認以下控制觀念，再建立隔離驗證的單點 MAC 框架。

```text
開始一個輸出：running_sum 清零，term_index 從 0 開始
    ↓
送出本項 pixel 請求，等待期間保持 term_index
    ↓
pixel_valid 有效：pixel_data 配對本項 weight
    ↓
product = multiply_pixel_weight(pixel_data, raw_weight, precision)
next_sum = accumulate_product(running_sum, product)
    ↓
不是最後一項：保存 next_sum，前進到下一項
最後一項：round_and_clamp(next_sum)，產生單點結果
```

在這個一次一筆的版本，先不提前移動項目 index，避免 pixel 回來時配到下一項的 weight。padding 回傳的零也是有效 pixel，照常完成這一項，乘積為零。

最後一項必須使用包含新 product 的 next_sum。若同一個 posedge 先寫 `running_sum <= next_sum`，又使用 `round_and_clamp(running_sum)`，後者讀到的是更新前的舊 sum，會漏掉最後一項；nonblocking assignment 不會在下一行立即完成更新。

### 單點 MAC 教學框架（2026-11-09）

core 內新增隔離的單點累加區塊，建立時保留四處 TODO MAC 給使用者填入，目前四處已修正。不修改外部介面、輸出或原有 SRAM 接線。建立此階段時 mac_start、mac_pixel_valid、mac_pixel_data 暫時綁零，point_mac_tb 透過 testbench-only force 驅動，並設定固定的 track_mode、weights_loaded 與 weight_mem。此測試仍隔離驗證 MAC；第五小步才改接 reader 回應，並新增另一個 reader_mac_tb 驗證 pending 控制。

| 訊號 | 用途 |
| --- | --- |
| mac_start | 閒置且 weights_loaded 時，開始一個輸出的累加 |
| mac_busy | 已開始但尚未處理完所有項目 |
| mac_pixel_valid / mac_pixel_data | 本項 pixel 的有效通知與資料，現在由測試提供 |
| mac_term_index | 當前項目的 weight index，空拍期間保持 |
| mac_precision | 從 track_mode 選出 W4 或 W8 |
| mac_product / mac_next_sum | 組合運算，不儲存狀態 |
| mac_sum | 在有效回應的 posedge 保存新 sum |
| mac_result / mac_result_valid | 最後一項完成後的結果，以及單拍通知 |

框架原本保留的四處核心運算（目前已填入，下方另記錄首次錯誤）：

1. mac_product：呼叫 multiply_pixel_weight，傳入 pixel、本項 weight 與 precision。
2. mac_next_sum：呼叫 accumulate_product，把本項 product 加到 mac_sum。
3. mac_sum：在有效回應時保存 mac_next_sum。
4. mac_result：最後一項使用 round_and_clamp(mac_next_sum)，不能使用舊 mac_sum。

本版本在開始的 edge 只清零，不同時接受第一項 pixel；busy 期間忽略 mac_start。每筆測試保持模式與權重不變，回應無 backpressure，整合時仍需遵守一次一項的請求／回應契約。

在 1151_hw3 目錄執行：

```sh
iverilog -g2012 -Wall -s point_mac_tb -o /tmp/test_point_mac.vvp \
    local_tests/test_barcode_start.v 01_RTL/core.v sram_4096x8/sram_4096x8.v \
    && vvp /tmp/test_point_mac.vvp
```

骨架編譯成功，在 51ns 的 K3/W4 第一項因 TODO 為 X，出現預期 FAIL（pixel/weight pairing or next sum）。這是歷史骨架結果，不表示完整單點測試通過。測試準備六種模式、最後一項令 sum=192/output=2 的案例、非對稱正負權重與不同 pixel、空拍、busy 時忽略 start、單拍結果、idle 多餘回應、非同步 reset 與恢復，共 13 個單點案例；修正後重跑，才能宣告 PASS。

新增隔離區塊後重跑 loader_tb，4096-byte 載入／SRAM 讀回／LSB 管線全數 PASS。此結果不驗收 MAC、reader 接線、卷積方向或完整影像卷積；Phase 06 尚未完成。

## 複習問答：signed、W4 與 MAC 控制

本節記錄使用者實際問過、容易再次混淆的問題，保留答案、推導與例子。

### 問題 1：pixel 是非負數，為什麼要轉 signed？

pixel 的數值仍是 0～255，沒有要把它變成負數。但是 weight 可以是負數，例如 pixel=100、weight=-0.5，乘積應該是 -50。Verilog 混用 unsigned 與 signed 運算元時，可能使運算以 unsigned 解讀；因此乘法函式把兩個運算元都準備成 signed。

不能直接寫 `$signed(pixel)`：8-bit 的 255 是 `11111111`，直接以 signed 8-bit 解讀會變成 -1。先在左邊補一個 0，再轉成 signed 9-bit，才能保留 +255：

```verilog
pixel_signed = $signed({1'b0, pixel});
```

```text
11111111  = unsigned 8-bit 的 255
011111111 = signed   9-bit 的 +255
```

重點：轉 signed 是為了與負權重安全運算，左補 0 是為了保留非負數值。只把 mac_product 宣告為 signed，不會自動把 unsigned 的乘法運算元改成 signed。

### 問題 2：W4 為什麼取最高四位，再在右邊補四個 0？

本作業把 W4 的有效資料放在輸入 byte 的高四位，低四位為零：

```text
raw_byte = [有效 signed weight 四位][低四位為零]
```

W4 使用 signed Q0.3：高四位當作 signed 整數解讀後，實際 weight 是該整數除以 8。W8 使用 signed Q0.7：整個 byte 當作 signed 整數解讀後，實際 weight 是該整數除以 128。

後續要共用乘法、累加與取整，所以把 W4 的整數分子乘以 16，分母從 8 統一成 128。乘以 16 就是在右邊補四個 0：

```verilog
decode_weight = $signed({raw_byte[7:4], 4'b0000});
```

| W4 高四位 | 原本的 signed 分子 | 原本實際 weight | 補零後的 signed 分子 | 共同尺度下的實際 weight |
| --- | --- | --- | --- | --- |
| 0100 | +4 | 4/8 = +0.5 | 01000000 = +64 | 64/128 = +0.5 |
| 1100 | -4 | -4/8 = -0.5 | 11000000 = -64 | -64/128 = -0.5 |

實際 weight 沒有改變，改變的是表示它的整數分子。這不是 sign extension，也不是把小數變成整數。W8 已經是共同尺度，直接 `$signed(raw_byte)`，不再補四個 0。

記法：pixel 左補零，保留正值；W4 右補零，統一小數尺度。累加暫存器變寬不改變尺度，mac_sum 仍保留七個小數位，最後才 round/clamp。

### 問題 3：if (!mac_busy) 裡面的 start 條件在做什麼？

這段接受「開始計算一個輸出 pixel」的通知，初始化這次累加，不是整顆電路的 reset：

```verilog
if (!mac_busy) begin
    if (mac_start && weights_loaded && weight_total != 5'd0) begin
        mac_busy <= 1'b1;
        mac_term_index <= 5'd0;
        mac_sum <= 21'sd0;
    end
end
```

| 條件 | 意思 |
| --- | --- |
| !mac_busy | 沒有正在計算其他輸出，可以開始新工作 |
| mac_start | 收到開始通知；權重收齊本身不會自動觸發 start |
| weights_loaded | 本次使用的權重已收齊 |
| weight_total != 0 | 有合法項目數：K3 是 9、K4 是 16、K5 是 25 |

全部成立才標記 busy=1、從 weight_mem[0] 開始，並將 sum 清零，避免累加到上一個輸出的總和。未符合 start 條件時，這三個暫存器保持原值。

開始的 posedge 只初始化，不同時處理第一項 pixel。這是 if/else if 結構，而且 <= 的 busy 更新不會立即改變當次分支；後續 posedge 才能在 busy=1 時進入回應分支。busy 期間收到 start，也不會清掉進行中的 sum。

權重可供多個輸出重複使用，但每個新輸出都要重新清 sum、從第一項開始。mac_result 不在 start 時清零，它保留上次結果直到新結果覆寫或 reset。

### 問題 4：沒看到 mac_pixel_valid 接訊號，它什麼時候會進來？

使用者提出此問題時尚未接 reader，當時明確綁零；第五小步的新回應接線另見下方框架紀錄：

```verilog
assign mac_start = 1'b0;
assign mac_pixel_valid = 1'b0;
assign mac_pixel_data = 8'd0;
```

正常執行 core 時不會自行 start，也不會收到 MAC pixel，因此不會自行進入乘加分支。只有 point_mac_tb 用 testbench-only force 提供 start、pixel 與 valid，隔離驗證此區塊；這不是已接好的卷積功能。

未來整合時的概念接線如下，目前尚未實作：

```text
source_pixel_reader.o_pixel_valid → mac_pixel_valid
source_pixel_reader.o_pixel_data  → mac_pixel_data
```

reader 取得影像 pixel，或產生 padding 的零之後，才通知 MAC「本項資料可以使用」。inside_image 是位置是否合法；mac_pixel_valid 是本項資料是否準備好，不能把兩者當作同一訊號。

若 reader 與 MAC 都用 posedge 暫存器，reader 在 E2 用 <= 更新 data/valid，MAC 在 E2 看到的仍是舊值；透過上述直接接線，MAC 最早在 E3 使用這次回應。reader 擷取 Q 的 edge，不同於 MAC 消費新資料的 edge。

### 問題 5：else if (mac_pixel_valid) 這段在做什麼？

它是 if (!mac_busy) 的 else if，所以在上升沿必須同時是 mac_busy=1、mac_pixel_valid=1，才處理本項：

```verilog
else if (mac_pixel_valid) begin
    mac_sum <= mac_next_sum;
    if (mac_term_index == weight_total - 5'd1) begin
        mac_result <= round_and_clamp(mac_next_sum);
        mac_result_valid <= 1'b1;
        mac_busy <= 1'b0;
    end else begin
        mac_term_index <= mac_term_index + 5'd1;
    end
end
```

先保存包含本項乘積的新 sum。不是最後一項就 index 加一；最後一項則取整／截限、產生一次結果通知並解除 busy。沒有有效 pixel 的空拍，sum 與 index 不變，不能重複累加 data 線上保持的舊 pixel。

K3 共九項，index 是 0～8，所以最後一項是 weight_total-1=8，不是 9。padding pixel=0 也是有效項目：乘積為零，但仍要完成這項並前進，否則會卡住或配錯後續 weight。

### 問題 6：mac_result 存在哪裡？會寫進 SRAM 嗎？

mac_result 是 core 內的 unsigned 8-bit 暫存器：

```verilog
reg [7:0] mac_result;
```

它由 posedge 的 <= 保存最後取整後的 pixel。這裡是跨 clock 保存的硬體暫存器，不是 SRAM，也不是結果陣列；只保存最近一次單點結果，不能保存整張影像。

| 訊號／儲存位置 | 保存什麼 | 更新時機 |
| --- | --- | --- |
| 影像 SRAM | 原始 4096 個 pixel | 影像載入時寫入，之後供讀取 |
| weight_mem | 最多 25 個 raw weight byte | 權重輸入握手時寫入 |
| mac_sum | 尚未取整的 signed 21-bit 累積值 | start 清零，每個有效項目更新 |
| mac_result | 最近一次取整／截限後的 8-bit pixel | 最後一項完成時更新，reset 清零 |
| mac_result_valid | 這個 cycle 是否有新結果 | 完成時為 1，下一個 edge 預設回 0 |

mac_result_valid 回到 0 不會清除 mac_result。下次 start 時結果也還保留，消費端必須看 valid，不能把舊數值當作新結果。

目前 mac_result 未接 o_out_data1 等正式輸出，也沒有結果 SRAM 寫入控制。結果、地址與 finish 如何送出，是後續整合工作。

### 問題 7：先前三個填空的答案為什麼是這些？

| 問題 | 答案 | 原因 |
| --- | --- | --- |
| term_index=5 的 pixel 配哪個 weight？ | weight_mem[5] | 同一項的 pixel 配同一項的 weight；index 從零開始，因此實際是第六項 |
| 何時前進 index？ | pixel 回來並完成本項乘加後 | 一次一筆的版本等待期間不提前改 index，避免 pixel 5 配到 weight 6 |
| 最後一項前 sum=128，最後 product=64？ | 新 sum=192，輸出=2 | 192/128=1.5，四捨五入為 2，未超出 0～255 |

來源地址用來選 SRAM pixel；term_index 用來選 weight_mem，不能把來源影像地址當成 weight index。兩者的用途與範圍不同。

## TODO MAC 填錯紀錄與正確寫法

### MAC 1：直接乘 raw byte，遺漏 signed 解讀

首次填法（不正確）：

```verilog
assign mac_product = mac_pixel_data * weight_mem[mac_term_index];
```

兩個運算元都是 unsigned，沒有使用 mac_precision 或 decode_weight。負權重會被當成正數；結果線宣告 signed 不能修正乘法當下的解讀。

例子：pixel=2、raw weight=C0。共同尺度下 C0 是 signed -64，正確乘積為 -128，代表實際值 -1；直接 unsigned 乘法卻是 2*192=384，代表 +3。W4 合法 raw byte 的低四位本來為零，因此部分正權重案例可能剛好通過，不能據此認定所有權重／模式正確。

正確填法（目前檔案已修正）：

```verilog
assign mac_product = multiply_pixel_weight(
    mac_pixel_data, weight_mem[mac_term_index], mac_precision
);
```

函式負責 pixel 左補零轉 signed、依 W4/W8 解讀 weight，再做 signed 乘法。這一步是接起已驗證的 helper，不需要重新手寫另一套解讀方式。

### MAC 2：直接加法可以成立，不要誤記成錯誤

首次填法：

```verilog
assign mac_next_sum = mac_sum + mac_product;
```

mac_sum 是 signed 21-bit，mac_product 是 signed 16-bit，兩個運算元都是 signed，因此這行會做 signed 延伸後相加，可以成立。不能把 MAC 1 的 unsigned 問題套到這裡，也不能說「所有直接用 + 都會錯」。

目前使用者改成重用 helper，讓延伸規則集中在同一個函式：

```verilog
assign mac_next_sum = accumulate_product(mac_sum, mac_product);
```

sign extension 增加保存位數，不改變分母 128，也不會丟掉七個小數位。

### MAC 3：第一次就正確，保存新 sum

```verilog
mac_sum <= mac_next_sum;
```

這行正確，保存的是舊 mac_sum 加上本項 product 的結果。但 <= 不會在下一行立即更新 mac_sum，同一個 always block 的下一行仍讀到舊值。最後一項取整必須直接使用 mac_next_sum。

### MAC 4：誤用 signed 8-bit 截限，沒有固定小數取整

首次填法（不正確）：

```verilog
mac_result <= (mac_next_sum > 21'sd127) ? 8'd127 :
              (mac_next_sum < -21'sd128) ? -8'd128 :
              mac_next_sum[7:0];
```

這混淆了兩件事：輸出 pixel 是 unsigned 0～255，不是 signed -128～127；mac_next_sum 仍保留七個小數位，不能直接與輸出的整數上限比較，也不能取低八位當 pixel。

例子：mac_next_sum=192 代表 1.5，正確結果是 2；首次寫法因為 192>127 而得到 127。負結果應截成 0；把 -128 寫入 unsigned 8-bit 結果，會留下 bit pattern 10000000，也就是 pixel 128，不是負 pixel。

正確填法（目前檔案已修正）：

```verilog
mac_result <= round_and_clamp(mac_next_sum);
```

helper 處理七個小數位的 round-half-away-from-zero，最後截限到 0～255。也要記住使用 mac_next_sum；若改用舊 mac_sum=128，例子會輸出 1 而不是 2，漏掉最後一項。

### 驗證歷史與目前界線（2026-11-09）

1. 未填骨架：51ns，K3/W4 第一項遇到 X，預期 FAIL。
2. 首次填入直接乘法與 signed 範圍截限：point_mac_tb 能編譯，但在 217ns 的 K3/W4 pattern=0 最終結果檢查 FAIL。此正權重案例的 sum 應為 192、輸出應為 2，首次截限式會得到 127。測試停在此處，不能說已跑過其他模式，也不能宣稱這次執行已動態觸發負權重錯誤。
3. 使用者改用 multiply_pixel_weight、accumulate_product、保存 mac_next_sum，以及 round_and_clamp(mac_next_sum)。前次更新筆記只確認程式碼；本次接續開發已重跑 point_mac_tb，13 個案例全數 PASS：六種 K/W 模式、空拍、busy 時拒絕重新 start、最後一項、結果單拍，以及非同步 reset／恢復。測試在 4600ns 結束，此時間不是整機效能指標。
4. 單點 MAC 驗證階段尚未接 reader；第五小步才接上 reader 回應與 pending 控制，目前串接的 local test 已通過。來源位置、自動 start 與正式 SRAM 控制尚未完成；分段測試通過不等於整張影像卷積、正式 testbench、合成或效能驗收通過。

## 第五小步：單筆請求與回應的 pending 控制

前三個獨立部分已驗證：來源位置計算、單筆 reader、單點 MAC。已提供 reader 回應與 pending 控制的待填框架，先確保同一項只送一次請求。本輪不加入來源位置迴圈、正式 SRAM 控制切換或整張影像輸出。

```text
本項來源位置 → reader 請求 → 等 pixel 回應 → MAC 累加 → 下一項
```

使用 tap_pending 記住「本項請求已被 reader 接受，但 MAC 尚未消化回應」。這不是另一份 pixel 陣列，只是一個跨 clock 保存的狀態旗標。

| 事件／狀態 | 控制動作 |
| --- | --- |
| mac_busy=1 且 tap_pending=0 | 可以提出本項請求 |
| request_valid=1 但 request_ready=0 | 尚未接受，保持本項資料與 index，不當成已送出 |
| 上升沿 request_valid && request_ready | 本項已接受，tap_pending 設為 1 |
| tap_pending=1 | 不再送本項或下一項請求，等待回應 |
| 上升沿 MAC 消化有效 pixel | 累加本項、依既有 MAC 規則前進 index 或完成，tap_pending 清為 0 |

不能只用 reader ready 判斷是否再送：padding 回應時 reader 可以仍是 IDLE、ready=1；影像內回應也會讓 reader 回到 IDLE，但 MAC 尚須在後續上升沿消化該 pixel。若忽略 pending，就可能在 index 尚未更新時重送同一項。

填空討論已說明三件事：valid=1/ready=0 不算接受；握手成功後要標記 pending；padding 即使 reader ready=1，也要等 MAC 消化該回應後才送下一項。使用者原本的理解與釐清如下。這是一次一項、正確性優先的控制，不宣稱已達 SRAM 的最快吞吐量。

### pending 控制框架（2026-11-09）

core 新增 u_source_reader 實例。reader 的 o_pixel_valid/o_pixel_data 接到 tap_pixel_valid/tap_pixel_data，再供 MAC 使用：

```verilog
assign mac_pixel_valid = tap_pixel_valid && tap_pending;
assign mac_pixel_data = tap_pixel_data;
```

有效回應也要有 pending，才代表目前真的有一項等待 MAC 消化。這層不是用 data 是否為零判斷 valid；padding 零仍正常接受。

框架原本保留的三處 TODO PENDING（目前使用者已填入）：

1. tap_request_valid 的最後條件：MAC 正在工作，而且沒有已接受但尚未完成的項目，才提出本項請求。
2. tap_request_valid && tap_request_ready 的分支：標記本項已被接受，等待回應。
3. mac_pixel_valid 的分支：MAC 在同一個 edge 消化該回應，解除 pending。

reset 與 MAC 閒置時清 pending 的邏輯已提供。等待回應時保持 pending，不提前更改 mac_term_index；index 仍由既有 MAC 在有效乘加後更新。padding 回應期間 reader ready 可能是 1，因此不能省略 pending gate。

本輪仍有以下刻意未接的部分：

- mac_start 綁零，未新增自動開始或所有輸出的位置迴圈。
- tap_location 綁為 13'd0；尚未由 source_pixel_location 產生。local test 依本項 index 提供 padding 或影像內位置，用來驗證傳遞契約，不驗收 kernel 的空間排列或卷積方向。
- tap_sram_q 預設接原有 sram_q，但 tap_sram_cen/wen/addr 尚未接原有 SRAM mux，正式影像 SRAM 仍由 loader/scanner 控制。不能直接讓 MAC 開始並宣稱 reader 已能從正式影像讀回 pixel。
- reader_mac_tb 用另一個真實 SRAM 模型透過寫入介面準備 96 個像素，將該模型 Q 接到 reader；這是 TB-only 隔離接線，不是新增完成版硬體 SRAM，也不是以人工 pixel 回應取代 reader。
- mac_result 仍只保存在內部暫存器，未接正式輸出。

在 1151_hw3 目錄執行：

```sh
iverilog -g2012 -Wall -s reader_mac_tb -o /tmp/test_reader_mac.vvp \
    local_tests/test_barcode_start.v 01_RTL/core.v sram_4096x8/sram_4096x8.v \
    && vvp /tmp/test_reader_mac.vvp
```

測試準備六種 K/W 模式，混合 padding 與真實 SRAM 讀取，檢查每項只接受一次請求、busy 期間禁止重送、pending 對應未完成數、pixel／weight 配對、逐項 sum、結果、無多餘請求與記憶體保持。此測試涵蓋初始非同步 reset，不宣稱已驗證串接後讀取中途的 reset；reader 自身的中途 reset 已由獨立測試覆蓋。

建立骨架時能編譯，但 995ns 在第一項請求發現 gate 為 X，預期 FAIL；這是歷史結果。新增框架後，原本 point_mac_tb 的 13 案例與 loader_tb 的 4096-byte 載入／SRAM 讀回／LSB 管線回歸全數 PASS。原本 MAC 測試以 force 隔離其輸入，不驗收 pending，pending 必須看下方 reader_mac_tb 的結果。

### pending 完成版驗證結果（2026-11-09）

使用者三處填法皆正確：請求 gate 使用 !tap_pending；握手接受後 tap_pending 設為 1；MAC 消化有效回應後清為 0。reset 與閒置清零仍保持原有邏輯，本次驗證未修改使用者 RTL。

```verilog
assign tap_request_valid = i_rst_n && mac_busy && !tap_pending;
```

```text
沒有等待中的項目 → 提出請求
握手成功         → pending=1，停止提出其他請求
MAC 消化回應     → pending=0，非最後一項才能開始下一項
```

重跑 reader_mac_tb 全數 PASS：K3/K4/K5 各搭配 W4/W8，合計 100 個 tap，其中 36 個 padding、64 次實際 SRAM 讀取。逐項確認一筆接受對應一筆消化、等待期間不重送、pending／index／sum 正確，並檢查結果、無多餘請求與 SRAM 內容保持。測試在 4550ns 結束，不是整機效能指標。

此 PASS 使用 TB 提供的來源位置與獨立 SRAM 接線，沒有驗收來源座標串接、正式影像 SRAM mux、自動 start 或正式結果輸出；串接後讀取中途的 reset 也仍未由此測試覆蓋。

下方問答保留建立本框架前的疑問與概念時序。reader 回應現在已有上述部分接線，但完整來源位置 → 正式影像 SRAM → reader → MAC → output 仍未完成。

### 問題 8：MAC 是什麼？與 reader 有什麼不同？

MAC 是 Multiply–Accumulate，意思是「乘法累加」。每收到一項資料，將本項 pixel 與 weight 相乘，再加入之前的總和：

```text
sum = sum + pixel × weight
```

以實際數值示範三項（此表不是 RTL 裡尚未取整的整數分子）：

```text
初始 sum = 0
第 1 項：sum = 0  + 10 ×  0.5  = 5
第 2 項：sum = 5  + 20 ×  0.25 = 10
第 3 項：sum = 10 + 10 × -0.5  = 5
```

本作業使用分母 128 的共同尺度，所以 RTL 保存的 mac_sum 分別是 640、1280、640；最後取整後才得到 pixel=5。不能把上表的實際數值與 RTL 的固定小數整數分子混在一起比較。

| 部分／訊號 | 負責什麼 |
| --- | --- |
| reader | 取得本項 pixel：讀 SRAM，或提供 padding 的零 |
| mac_product | 本項 pixel × 對應 weight 的乘積 |
| mac_next_sum | 舊 mac_sum 加上本項乘積 |
| mac_sum | 跨 clock 保存目前累積總和 |
| mac_result | 全部項目完成後，取整／截限的單點結果 |

卷積的一個輸出需要把視窗內各項乘積全部加起來。K3 有九項，因此單點 MAC 完成九次乘加後才取整／截限，不是每一項都先取整，也不是 reader 本身已經完成卷積。

### 問題 9：valid=1、ready=0 算接受嗎？ready 在哪裡？

使用者首次回答「算」，理由是把 ready 理解成正在處理，並認為 valid=1 會進入 case 的 IDLE 內部。這兩個理解都需要分開修正。

reader ready 就是 source_pixel_reader 的 o_request_ready：

```verilog
assign o_request_ready = i_rst_n && state == IDLE;
```

ready 表示「現在可以接受新請求」，不是「正在處理」。它由目前 state 與 reset 決定，不是由請求端直接選成 0 或 READ；READ 是 state 名稱，ready 則是一個 bit。

| 狀態 | ready | 含義 |
| --- | --- | --- |
| reset 有效 | 0 | 不接受請求 |
| reset 解除且 IDLE | 1 | 可以接受新請求 |
| READ／CAPTURE | 0 | 已有進行中的讀取，不能接受新請求 |

case (state) 根據儲存的 state 選分支，valid=1 不會讓程式跳到 IDLE。即使在 IDLE，內部仍要通過這個握手條件：

```verilog
case (state)
    IDLE: begin
        if (i_request_valid && o_request_ready) begin
            // 接受本項請求後，才選影像讀取或 padding 路徑。
        end
    end
endcase
```

以上是條件位置示意，不是取代 reader 的完整程式。只有上升沿時 valid 與 ready 同時為 1，才算接受。

| valid | ready | 是否接受 |
| --- | --- | --- |
| 0 | 0 | 否，沒有請求且不能接受 |
| 0 | 1 | 否，可以接受，但沒有請求 |
| 1 | 0 | 否，提出了請求，但尚未被接受 |
| 1 | 1 | 是，在該上升沿接受 |

valid=1/ready=0 時，請求端應保持該筆 valid 與資料，直到握手成功，不更新本項 index，也不將 tap_pending 當成已送出而設為 1。握手成功後 tap_pending=1，使用者這題原本回答 1 是正確的。

### 問題 10：padding 在這裡是什麼？為什麼 ready=1 仍要等 MAC？

padding 是「影像範圍外的位置，以 pixel=0 代替」，本作業使用 zero-padding。不是把零存入另一張 SRAM，也不是跳過該項。

例如 K3 計算左上角輸出 (0,0)，需要以下九個來源位置：

```text
(-1,-1)  (-1,0)  (-1,1)
( 0,-1)  ( 0,0)  ( 0,1)
( 1,-1)  ( 1,0)  ( 1,1)
```

合法影像座標只有 0～63，負座標不存在，所以實際提供給乘加的九項為：

```text
   0          0          0
   0       pixel(0,0)  pixel(0,1)
   0       pixel(1,0)  pixel(1,1)
```

source_pixel_location 對影像外位置回傳 inside_image=0。reader 在 IDLE 接受這項請求後，直接產生：

```verilog
o_pixel_data <= 8'd0;
o_pixel_valid <= 1'b1;
```

這代表「有效的零 pixel」，不代表沒有資料。MAC 仍處理 sum + 0 × 本項 weight；sum 不變，但本項完成，index 必須前進，K3 在邊角仍處理完整九項。padding 零是 reader 當下產生，不發出該項 SRAM 讀取，也不額外寫進影像 SRAM；地址 0 本身仍可能是合法 pixel(0,0)，不能單看地址判斷 padding。

padding 不需要 READ／CAPTURE，reader 留在 IDLE，所以 o_request_ready 仍可為 1。但是 reader 可以再收，不等於 MAC 已消化本項。以下是未來直接串接 reader／MAC 並加入 pending 控制時的概念時序，並非目前已完成的 RTL 接線：

| 時間點 | reader | pending 控制與 MAC |
| --- | --- | --- |
| E0 前 | IDLE、ready=1，請求端提出 padding 項 | tap_pending=0，本項 index 保持 |
| 上升沿 E0 | 握手接受 padding；之後 pixel=0、valid=1，仍在 IDLE | tap_pending 設為 1，MAC 當次尚未看到新回應 |
| E0 後至 E1 前 | ready 仍是 1，回應有效 | pending=1，不重送本項，也不送下一項 |
| 上升沿 E1 | 將回應 valid 清回 0 | MAC 看到前一拍的有效零，完成乘加；pending 清為 0，非最後一項則 index 前進 |
| E1 之後 | 可以接受新請求 | 若 MAC 尚未完成全部項目，才可提出下一項，最早在後續上升沿接受 |

第 3 題填空答案是 MAC：即使 reader ready=1，仍要等 MAC 消化這項 pixel 後才送下一項。tap_pending 是用來記住「reader 已接受，但 MAC 尚未完成本項」，避免在舊 index 尚未更新時重複送出同一項。

### 問題 11：tap 是什麼？是一個輸出 pixel 嗎？

tap 指 kernel 視窗中的一個取樣位置，對應一項 pixel 與 weight 的乘加，不是整個輸出 pixel。以逐列排列的 K3 視窗示意：

```text
tap 0   tap 1   tap 2
tap 3   tap 4   tap 5
tap 6   tap 7   tap 8
```

每個 tap 完成一次 sum + pixel × weight；一個 K3 輸出需完成九個 tap，K4／K5 分別需 16／25 個。padding 也算一個 tap，只是這個位置提供 pixel=0。

tap_location 是本項來源位置；tap_request_valid 提出本項讀取請求；tap_pixel_data 是本項回來的 pixel；tap_pending 表示本項已接受但 MAC 尚未消化。以上排列只是概念圖，不能用來宣稱目前已驗證正式 kernel 的空間排列或卷積方向。

## 第六小步：單點 tap 座標框架（2026-11-09）

這一步把 mac_term_index 對應到視窗中的 tap_row／tap_col，交給既有 source_pixel_location 產生來源位置。使用計數器逐列走訪，不使用可變 K 的除法。輸出座標與 mode 在一次單點運算期間必須保持固定；正式 kernel 排列與卷積方向仍需依規格確認，本輪使用逐列排列的 local reference。

### 填空確認與使用者答案

1. K3 的 tap=(0,2) 完成後，下一項是 row=1、col=0。使用者回答正確：到列尾時 col 歸零、row 加一。
2. K3、padding=1、輸出=(0,0)、tap=(1,2)，來源 row=0-1+1=0、col=0-1+2=1，位置=(0,1)，需要讀 SRAM。使用者回答正確；地址為 1，且 inside_image=1。
3. 選 B：在 MAC 消化有效 pixel 回應時前進。使用者回答正確；reader 接受請求不代表本項已完成，等待期間位置與 weight index 都必須保持。

### 框架提供的四處運算

mac_kernel_size 由既有 track_mode 解出 K3／K4／K5，與 weight_total 在同一個 case 中設定。mac_output_row／mac_output_col 暫時固定為 (0,0)，測試可指定不同輸出點，但不加入正式輸出座標迴圈。

tap_row／tap_col 為 3-bit 暫存器，可表示 kernel index 0～4；非同步 reset 與合法 mac_start 時歸零。非最後一項且 mac_pixel_valid 時才更新座標；最後一項保留末端座標，下一次 start 再重設。框架原本留下以下四處供使用者填入，目前皆已完成，其餘時序框架由助手提供：

| TODO | 要填的核心邏輯 |
| --- | --- |
| TAP 1 | 呼叫 source_pixel_location，依序傳入輸出 row、輸出 col、K、tap row、tap col |
| TAP 2 | 判斷目前 tap_col 是否是這個 kernel 的最後一欄 |
| TAP 3 | 換列時 tap_row 加一；tap_col 歸零已提供 |
| TAP 4 | 未到列尾時 tap_col 加一；tap_row 保持不變 |

### 測試框架與目前結果

沿用 reader_mac_tb，加上 WALK_LOCATION 參數與 tap_walk_tb 頂層，不另複製一份 reader／MAC 測試。新模式預載完整 4096-byte 真實 SRAM，只由 TB 提供 start、mode、weights_loaded、輸出座標與獨立 SRAM Q；不 force tap_location、tap 座標或 pixel 回應。TB 的 reference 使用整數除法／餘數獨立算位置，不呼叫 DUT helper。

準備 K3/K4/K5 × W4/W8 × 六個位置，共 36 個單點／600 tap：四個角落、內部 (20,21) 與近邊界 (1,1)。檢查逐列順序、等待期間座標保持、每項位置／padding／pixel、pending、sum、讀取次數、最終結果、末端座標與 SRAM 保持；涵蓋初始 reset 與連續單點 start，不涵蓋串接中途 reset 或正式 SRAM mux。

```sh
iverilog -g2012 -Wall -s tap_walk_tb -o /tmp/test_tap_walk.vvp \
    local_tests/test_barcode_start.v 01_RTL/core.v sram_4096x8/sram_4096x8.v \
    && vvp /tmp/test_tap_walk.vvp
```

命令在 1151_hw3 目錄執行。框架可編譯，40995ns 在 K3、輸出 (0,0)、term=0 發現 tap_location=X，預期 FAIL，尚未宣稱 36 個單點 PASS。原本 reader_mac_tb 六模式與 point_mac_tb 13 案例回歸 PASS；前者仍 force 來源位置，後者仍 force pixel 輸入，不能把它們的 PASS 當成新座標框架已完成。

### 使用者填入後的編譯錯誤（2026-11-09）

以下保留修正前的學習紀錄；最新完成版結果見下方 PASS 紀錄。

TAP 2～4 的換列條件與 row／col 加一，程式檢視正確，但目前尚未通過動態座標測試。使用者原本的 TAP 1 保留如下：

```verilog
assign tap_location = source_pixel_location(mac_output_row, mac_output_col, mac_kernel_size, top_row);
```

重跑 tap_walk_tb 時，Icarus 在 elaboration 階段報告 top_row 無法綁定，以及函式參數缺少；模擬尚未開始，不是新的時序或算術 FAIL。

1. 名稱應為已宣告的 tap_row，不是 top_row。
2. 函式需要五個參數：輸出 row、輸出 col、K、kernel row、kernel col。除了更正名稱，還必須補上 tap_col。

建議使用者自行修正為以下呼叫，再由助手重跑驗證；本次未代改 RTL：

```verilog
assign tap_location = source_pixel_location(
    mac_output_row, mac_output_col, mac_kernel_size, tap_row, tap_col
);
```

tap_row + 1／tap_col + 1 在目前合法 0～4 的座標範圍可用，不是此次錯誤。若要明確表達常數位寬，可寫成 + 3'd1，但不必為了編譯阻礙改動這兩處。

### tap 座標完成版驗證結果（2026-11-09）

使用者先將 top_row 更正為 tap_row，再補上第五個參數 tap_col，保留原本 TAP 2～4 的換列與加一運算。助手未修改使用者 RTL，直接重跑上述 tap_walk_tb：

```text
PASS: tap walk 36 points, row-major coordinates, padding, reader/MAC sums and intact SRAM
```

六種 K/W 模式各測六個位置，共 36 個單點／600 tap 全數 PASS。逐項來源位置、padding、有效 pixel、座標與 index 在等待期間保持、pending、乘加 sum、讀取次數與最終結果皆符合獨立 reference；連續 start 重設座標、最後一項保持末端位置與完整 4096-byte SRAM 內容保持也通過。模擬在 61490ns 結束，包含 TB 預載與多個案例，不是正式卷積效能指標。

此測試由 TB 提供輸出座標、start 與獨立 SRAM 接線，不 force 來源位置或 pixel 回應；因此驗證的是單點來源位置→reader→MAC 的 local 路徑。正式影像 SRAM mux、自動 start、整張影像輸出座標迴圈、正式輸出與串接中途 reset 尚未驗收，Phase 06 仍未完成。

## 第七小步：正式影像 SRAM 交接框架（2026-11-09）

本輪只把 loader／scanner 與 tap reader 接到同一顆 core 影像 SRAM 的 mux，不加入自動 start、整張影像輸出或正式結果介面。Q 原本已接到 tap_sram_q，但若 CEN／WEN／地址仍由 scanner 控制，reader 不能讀到自己指定的位置。

### 問題 12：scan 做什麼？為什麼權重收齊還不能交接？

scan 是逐一讀取影像地址 0～4095，取 pixel 的 LSB 組成條碼 bit 串，尋找 Start／K／W／Stop 並確認連續十列一致，不是卷積。scanner 使用單一 bit；之後 tap reader 才把完整 8-bit pixel 交給 MAC。例如 pixel=8'b10110101，scanner 取最後的 1，MAC 使用完整 pixel 值。

read_finished 表示最後一個掃描讀取請求已送出，不代表後續資料都處理完。scan_done 的既有條件還要求 read_pending、pixel_valid、candidate_valid 都清空。scanner 與 MAC 使用同一顆單埠 SRAM，不能同時任意指定不同地址。

使用者對「image_loaded=1、weights_loaded=1、scan_done=0 能否交接」原本回答「可以」。這題應為「不可以」：權重收齊只代表 weight_mem 就緒，不代表 scanner 已放棄 SRAM。掃描未完成時，控制權仍留給 scanner；必須等三個條件同時成立。第 2 題選 tap_sram_addr、第 3 題 WEN=1 皆正確。

### 框架與四處 TODO

新增 tap_sram_owned 作為交接資格，使用同一個旗標選 CEN／WEN／地址，並加入 tap_request_valid 的 gate。沒有取得控制權，即使 MAC busy 也不能提出 tap 請求；取得後，沿用原本 pending 與 reader 時序。交接資格不以 mac_busy 切換，reader 閒置時由自身 CEN 停止讀取。

| TODO | 使用者要填的核心邏輯 |
| --- | --- |
| SRAM 1 | image_loaded 與 weights_loaded 已列入，補上掃描與待處理資料完成的條件 |
| SRAM 2 | reader 接手時，選它的 active-low CEN；不能固定啟用，padding／閒置不需要讀取 |
| SRAM 3 | reader 接手時，選只讀 WEN，值必須為 1 |
| SRAM 4 | reader 接手時，選它已鎖存的 SRAM 地址 |

其餘 loader／scanner 的 CEN／WEN／地址選擇保持原有公式。reset 時交接資格為零，原有 reset 保護維持停用 SRAM、禁止寫入。這是可編譯的待填框架，尚未通過正式交接驗證。

### 測試與目前結果

沿用 reader_mac_tb，新增 CORE_MEMORY 模式與 sram_handoff_tb 頂層。新模式經正式 i_in_valid／o_in_ready 載入 1024 個 word 到 core 的 u_image_sram，不用 force 或直接寫入影像 SRAM。TB 提供 K/W、weights_loaded、權重、單點 start 與輸出座標，繞過正式條碼配置／權重接收流程；不 force tap_sram_owned、scan_done、SRAM Q、mux 控制、tap 位置或 pixel 回應。

準備一個在掃描期間 start 的 K3/W4 單點，確認 MAC 等待交接而不提前送 tap；隨後六模式 × 六位置共 36 個單點，合計 37 個單點／609 tap。檢查正式 loader 內容、4096 個掃描 pixel 的地址與 LSB、最後請求後的管線尾端、未收齊權重不授權、mux 控制、pixel／sum／結果及完整影像保持。只涵蓋初始 reset，不涵蓋讀取中途 reset；也不驗收正式卷積方向、自動 start、正式輸出或效能。

```sh
iverilog -g2012 -Wall -s sram_handoff_tb -o /tmp/test_sram_handoff.vvp \
    local_tests/test_barcode_start.v 01_RTL/core.v sram_4096x8/sram_4096x8.v \
    && vvp /tmp/test_sram_handoff.vvp
```

命令在 1151_hw3 目錄執行。目前可編譯，51221ns 發現 image 已載入、權重旗標為 1 但交接資格為 X，預期 FAIL，尚未宣稱 37 個單點 PASS。新增框架後 loader_tb 的 4096-byte 載入／讀回／LSB 管線、reader_mac_tb 六模式、tap_walk_tb 36 單點回歸 PASS。後兩者仍用獨立 SRAM 與 TB force 的交接資格，不能當成正式 SRAM mux 已通過。

### 使用者填入後：固定 CEN 的錯誤（2026-11-09）

使用者補上 scan_done、只讀 WEN=1 與 tap_sram_addr，這三處程式檢視正確。原本 SRAM 2 寫法保留如下：

```verilog
assign sram_cen = tap_sram_owned ? 1'b0 : !(i_rst_n && (word_pending || image_loaded));
```

重跑 sram_handoff_tb，可編譯，但在 92201ns 報告 SRAM reader CEN mux FAIL；目前尚未宣稱 37 個單點／609 tap 通過。本次助手未修改使用者 RTL。

tap_sram_owned 表示「reader 有權控制 SRAM」，不是「reader 每一拍都需要讀 SRAM」。固定 CEN=0 會在接手後每一拍啟用，包括 padding、等待與閒置；WEN=1 雖然不會寫壞影像，但仍產生多餘讀取，不符合目前 reader 的單項讀取時序。

source_pixel_reader 已用 state==READ 決定 tap_sram_cen。應讓 SRAM 跟隨這個控制訊號，而不是再固定啟用：

```verilog
assign sram_cen = tap_sram_owned ? tap_sram_cen : !(i_rst_n && (word_pending || image_loaded));
```

| reader 狀態／事件 | reader 的 CEN | SRAM 動作 |
| --- | --- | --- |
| IDLE，包括 padding 回應 | 1 | 不讀取 |
| READ | 0 | 在上升沿讀取鎖存的地址 |
| CAPTURE | 1 | 不再讀取，reader 擷取前次讀取留下的 Q |

交接資格與實際讀取啟用是不同概念。建議使用者只修正 SRAM 2，其餘三處保持，再重跑正式 SRAM 交接測試。

### 問題 13：一直讀 SRAM 也不影響吧？

使用者問「為什麼這邊要控制 cen，就都讀也不影響吧」。就目前 reader 鎖住地址、MAC 只在有效回應時取用 pixel 的設計，一直讀不一定會造成算術結果錯誤，可能只是反覆讀同一個地址。前次 92201ns FAIL 檢查的是 CEN 是否符合 reader 控制，不是已觀察到 MAC 算錯。

控制 CEN 的目的是讓每個影像內 tap 只在 READ 時發出一次讀取，避免 padding、CAPTURE、等待與閒置的多餘 SRAM 活動及動態功耗。這是本輪採用的讀取控制契約，不應把「多餘讀取」說成「多讀一定功能錯」。目前未量測實際功耗。

### SRAM 交接完成版驗證（2026-11-09）

使用者將 SRAM 2 的固定 1'b0 改為 tap_sram_cen，保留 scan_done 授權、只讀 WEN=1 與 tap_sram_addr。助手未修改使用者 RTL，重跑 sram_handoff_tb：

```text
PASS: core SRAM handoff 37 points, loader, 4096 scanner pixels/tail, delayed requests, mux, reader/MAC and intact image
```

37 個單點／609 tap 全數 PASS。經正式輸入載入的 4096-byte 影像、4096 個掃描 pixel 的地址／LSB、掃描尾端等待、MAC 提早 start 時不提前送 tap、缺權重不授權、SRAM mux、pixel／sum／結果與影像保持皆通過。模擬在 113050ns 結束，包含載入、掃描與多個案例，不是正式卷積效能指標。

本測試沒有 force SRAM 控制、Q、授權、tap 位置或 pixel 回應，但仍由 TB 提供模式、權重與 weights_loaded、start、輸出座標。因此此 PASS 不等於正式條碼／權重流程加自動 start 的全路徑通過；正式結果輸出、整張影像座標迴圈、串接中途 reset、規格卷積方向與合成／gate／效能仍未驗收。下一小步才處理第一個輸出點的自動 start，Phase 06 尚未完成。

## 第八小步：第一點自動 start 框架（2026-11-09）

本輪只讓輸出點 (0,0) 在就緒後自動啟動一次，仍使用內部 mac_result／mac_result_valid，不加入正式結果輸出或整張影像迴圈。新增 first_point_started，記住這張影像的第一點已啟動；與 mac_busy 的「現在是否正在算」不同。完成運算後保留此旗標，只有 reset 才清除。

### 問題 14：nonblocking 可以讓尚未就緒的第一點先 start 嗎？

使用者對 tap_sram_owned=0 是否可自動 start 回答「可以，判定原因都是 non-blocking assign」。本輪自動啟動策略是取得 SRAM 控制權後才開始，所以答案應為不可以。nonblocking 的 <= 決定暫存器在上升沿後更新，不會把尚未成立的就緒條件視為成立；時脈分支在該 edge 仍判斷更新前的值。mac_start 與 tap_sram_owned 的 assign 是組合接線，也不是 nonblocking 暫存器更新。

先前 sram_handoff_tb 強制 MAC 提早 start，讓 busy 等待 SRAM，再靠 tap_request_valid 的 ownership gate 阻止提前請求，這是測試允許的等待情境。不能用這個 TB 強制情境推論目前要實作的自動 start 應提前發生；自動控制選擇就緒後才啟動。

### 問題 15：已啟動旗標是哪個？mac_busy=0 是從沒算過嗎？

使用者對「算完後已啟動旗標為 1 是否再 start」表示不確定旗標是哪個。當時 first_point_started 尚未新增，只是在說明下一步的設計，不是使用者漏看既有程式。現在框架才真正新增此 reg。

使用者對「在 MAC 接受 start 還是結果完成時設旗標」選 A，正確；再次確認 mac_busy=0 的意思時回答「現在沒在算」，亦正確。mac_busy 在完成後會清為 0，但 first_point_started 應保留為 1，防止就緒條件持續成立時重算同一點。

### 三處 TODO START

| TODO | 使用者要填的核心邏輯 |
| --- | --- |
| START 1 | mac_start 已要求 reset 解除、取得 SRAM、MAC 閒置及非零 weight_total，補上第一點尚未啟動的條件 |
| START 2 | 非同步 reset 時，給 first_point_started 可允許下一張影像啟動的初始值 |
| START 3 | 在既有 MAC 接受 start 的分支，記住第一點已啟動 |

旗標沒有每拍預設清零，也不在 mac_result_valid 時清除。除了 reset 與接受 start，其餘時間保持原值；既有 MAC 算術、tap／pending 與 SRAM mux 未改動。

### 測試範圍與目前結果

共用 reader_mac_tb，新增 AUTO_FIRST 模式與 auto_first_point_tb 頂層。新模式不 force mac_start、輸出座標、started 旗標、ownership、SRAM Q／mux 或 pixel；仍由 TB 提供 K/W、權重與 weights_loaded，影像走正式輸入載入 core SRAM，第一點使用固定 (0,0)。這仍不是正式條碼／權重接收全路徑驗收。

準備六種模式／100 tap，每個案例重新 reset 與載入影像；W4 案例的權重旗標早於掃描完成，W8 案例等掃描完成後才設權重旗標。檢查等待就緒、接受 start 同拍記住旗標、每次 reset 僅一次 start／結果、完成後 20 拍不重送、獨立座標與 pixel／sum／結果、完整掃描與影像保持。涵蓋初始及案例間 reset，不涵蓋運算中途 reset、正式輸出、卷積方向或效能。

```sh
iverilog -g2012 -Wall -s auto_first_point_tb -o /tmp/test_auto_first_point.vvp \
    local_tests/test_barcode_start.v 01_RTL/core.v sram_4096x8/sram_4096x8.v \
    && vvp /tmp/test_auto_first_point.vvp
```

命令在 1151_hw3 目錄執行。框架可編譯，3ns 發現 initial started flag reset 為 X，預期 FAIL，尚未標記六模式 PASS。新增框架及共用測試模式後，sram_handoff_tb 的 37 單點回歸 PASS；此測試仍 force mac_start，不驗收新的自動 start 或 started 旗標。

### 問題 16：為什麼新增旗標？它是否驅動 point += 1？

使用者問「為什麼要新立一個 flag for first_point_started」，並推論旗標為 1 才驅動 point += 1。旗標記住已接受 start，不表示算完，也不推進輸出座標。目前輸出固定 (0,0)，沒有 point 迴圈。mac_busy 在未啟動與完成後都是 0，所以單靠 !mac_busy 無法區分這兩種情況；first_point_started 在接受 start 時設 1，直到 reset 才清除。

### 問題 17：重複算不影響數值，是否只是增加 dynamic power？

使用者問「重複算聽起來也沒什麼問題」，後來整理為「不影響結果，但會增加 dynamic power」。在影像、權重與座標都不變時，重算可得到相同數值，不能把重複運算直接說成算術錯誤。不過若只用 !mac_busy，完成後 busy 清 0、其餘就緒條件仍成立，下一個上升沿便再接受 start，重新清 index／sum／tap 並計算 (0,0)。這會持續 SRAM 讀取與乘加切換，並反覆發出 mac_result_valid，而不是本步要求的一次完成通知。沒有實際功耗量測。

### 問題 18：second point 和 last point 也各需要一個旗標嗎？

使用者問「難道 second point、last point 不用 flag？」這個名稱是目前只算第一點的小步驟限制，不是完整卷積架構。整張影像不需要每點一個旗標，可以共用目前座標與 WAIT／START／RUN／NEXT／DONE 控制狀態：收到結果後保存結果、推進座標再開始下一點，最後一點完成則進入 DONE。控制器記住整體進度，可取代此一次性旗標；這些狀態尚未實作。

### START 填空原始錯誤與實測（2026-11-09）

使用者已填 START 2 為 first_point_started <= 1'b0、START 3 為 first_point_started <= 1'b1，兩者正確；START 1 原始答案如下：

```verilog
assign mac_start = i_rst_n && tap_sram_owned && !mac_busy &&
                   (weight_total != 5'd0) && first_point_started;
```

reset 後旗標為 0，此條件要求旗標為 1，所以第一次 start 永遠不成立；旗標只能在接受 start 時變 1，形成無法起步的循環等待。START 1 應使用 !first_point_started，代表尚未啟動才允許開始。RTL 留給使用者修正，不由助教代填。

實際執行 auto_first_point_tb，可編譯，但第一個 K=3、W=4 案例在 111230ns 出現 FAIL: reader/MAC final counts or result。這與檔案中反向的啟動條件一致；不是先前 3ns 的 reset=X 框架失敗。其餘五模式尚未跑到，不標記六模式 PASS，不進入下一個 RTL 步驟。

### START 修正後結果（2026-11-09）

使用者將 START 1 改為 !first_point_started，START 2／3 保持 reset=0、接受 start=1，三處邏輯完成。使用者再次要求解釋整行 assign：所有 && 條件都成立才使 mac_start=1；reset 解除、SRAM 控制權就緒、MAC 閒置、非零權重數量且尚未啟動，是不同的限制。assign 是組合邏輯；上升沿接受 start 後，busy／started 的暫存器更新使 start 回 0。

重跑 auto_first_point_tb，六模式／100 tap、權重早到／晚到、每次 reset 一次 start／結果、完成後不重算及影像保持全數 PASS，557490ns 結束。這取代目前狀態中的 111230ns FAIL，但原始錯誤與失敗紀錄保留供複習。此測試仍由 TB 提供模式與權重旗標。

## 第九小步：正式配置／權重輸入接到第一點（2026-11-09）

本輪只加測試，不改 RTL；依使用者「如果只是 test 直接幫我完成」的流程，由助教完成驗證。既有 public_config_tb 在配置完成且 scan 排空後結束，無法證明正式權重輸入會讓第一點自動開始。因此加入 VERIFY_FIRST 參數與 public_first_point_tb 頂層，沿用官方 testbed 的影像、條碼、權重檔案與 send_word 握手；沒有 force 模式、權重、旗標、SRAM 或 start。

檢查正式配置一次、接受權重 word 數為 ceil(K*K/4)、weight_count／weight_total、每一筆接收 raw byte。使用獨立 TB 整數運算，依目前 row-major 權重順序與 padding 計算 (0,0) 的 pixel、signed 權重、sum、取整與 clamp，不呼叫 DUT helper。再檢查內部結果、最後 index、固定座標、一次 start／結果、20 拍後不重啟、輸入停止、SRAM CEN 關閉，以及全部 4096 影像 bytes 保持不變。

```sh
# 在 1151_hw3/01_RTL 目錄執行；tb1 可替換為 tb2～tb6。
iverilog -g2012 -Wall -Dtb1 -s public_first_point_tb \
    -o /tmp/test_public_first_tb1.vvp ../00_TESTBED/testbench.v \
    ../local_tests/test_barcode_start.v core.v ../sram_4096x8/sram_4096x8.v \
    && vvp /tmp/test_public_first_tb1.vvp
```

| 模式 | 內部第一點驗證 | 結束時間 |
| --- | --- | --- |
| tb1：K3/W4 | PASS | 46342ns |
| tb2：K3/W8 | PASS | 46342ns |
| tb3：K4/W4 | PASS | 46462ns |
| tb4：K4/W8 | PASS | 46502ns |
| tb5：K5/W4 | PASS | 46552ns |
| tb6：K5/W8 | PASS | 46552ns |

新增參數後，預設 public_config_tb 的 tb1 配置專用回歸亦 PASS，46127ns 結束。編譯只有既有 inherited timescale 警告；K3／K4 的權重檔僅 9／16 筆，官方 TB 宣告 25 格，因此 $readmemh 提示資料不足，測試只檢查有效 K*K 筆並通過。

範圍限制：只比較內部第一點與上述 row-major 整數參考，未比較官方 golden；尚未驗證正式卷積方向、任何卷積結果輸出、4096 點迴圈、最後 finish、運算中途 reset、gate 或效能。不能把這六組 PASS 說成官方完整測試通過。

下一個 RTL 小步才將第一點結果送到輸出埠：先確認完成事件、資料來源與位址，再提供待填框架；不在本輪加入輸出或迴圈。

## 第十小步：第一點輸出框架（2026-11-09）

範圍只把 (0,0) 的最終八位元結果送到輸出埠 1，valid 拉高一拍；不加入輸出座標迴圈，也不因第一點完成就拉高整張影像的 o_exe_finish。

### 問題 19：這是 (0,0) 的最終結果嗎？線性輸出位址是什麼？

使用者問「這步是指把 (0,0) 的最終卷積運算輸出嗎」，並回答完成事件為 mac_result_valid、資料為 mac_result，兩者正確。這是完成 K*K 個 tap 的乘加、取整與 clamp 後的輸出，不是原圖 (0,0) 的 pixel，也不是單一 tap 的乘積。

使用者對第三題表示「這題看不懂」。位址告訴接收端這筆結果屬於輸出影像哪個位置；64 欄的 row-major 線性位址為 row*64+col。例：(0,0) 為 0、(0,1) 為 1、(0,63) 為 63、(1,0) 為 64，所以第一點的 o_out_addr1 為 12'd0。這是輸出位置，不是 reader 每個 tap 使用的來源 SRAM 位址。

### 三處 TODO OUTPUT 與時序

沿用既有負責輸出埠的 always 區塊，沒有另開 always 驅動同一批 reg。原本配置分支保留優先權，新增 else if (config_sent && 待填條件)，只填這三個核心值：

| TODO | 使用者要填的核心邏輯 |
| --- | --- |
| OUTPUT 1 | 表示 MAC 有新完成結果的訊號 |
| OUTPUT 2 | 要複製到 o_out_data1 的已完成八位元結果 |
| OUTPUT 3 | (0,0) 的線性輸出位址 |

o_out_valid1 <= 1'b1 已提供；區塊每拍預設將 valid 清 0，因此事件結束後下一拍回到 0，資料與位址則保持。舊的三處 START 只移除 TODO 字樣，註解與邏輯保留，方便搜尋只找到本輪填空。

最後一個 tap 在 E0 上升沿被 MAC 消化後，mac_result／mac_result_valid 才透過 nonblocking 更新。輸出 always 在 E0 仍讀到舊 valid，應在 E1 上升沿讀取新結果並更新輸出；E2 將輸出 valid 清回 0。不要把「同一個上升沿後訊號都更新」誤認為同沿的另一個 always 能讀到更新後值。

### 輸出測試與目前結果

共用 public_config_tb，新增 VERIFY_OUTPUT 與 public_first_output_tb 頂層；不 force 任一核心訊號，繼續使用官方影像／配置／權重輸入與既有獨立整數參考。配置階段的 valid pattern 為 0011，第一點結果為 0001，分開檢查；結果輸出後不再把埠 1 的新資料誤認成配置資料遭修改。原有 public_first_point_tb 接受合法結果輸出，但不要求一定已有輸出；新模式則要求它出現。

新測試檢查 MAC 結果完成後的下一個上升沿輸出、埠 1 資料與位址 0、其他 valid 為 0、不能提前／重複／持續多拍、資料與位址保持、20 拍後僅一筆結果，以及官方 TB 實際捕捉 output_writes=1、out_mem[0] 符合獨立參考。既有權重／MAC／影像保持檢查保留，o_exe_finish 應維持 0。

```sh
# 在 1151_hw3/01_RTL 目錄執行。
iverilog -g2012 -Wall -Dtb1 -s public_first_output_tb \
    -o /tmp/test_public_first_output_tb1.vvp ../00_TESTBED/testbench.v \
    ../local_tests/test_barcode_start.v core.v ../sram_4096x8/sram_4096x8.v \
    && vvp /tmp/test_public_first_output_tb1.vvp
```

三處仍為 X 的框架可編譯。tb1 在 46248.5ns 出現 Public first output missing or invalid; fill TODO OUTPUT 1，是預期 FAIL，不是輸出 PASS；其他五種模式的輸出尚未執行。本輪共用測試修改後，public_config_tb 的 tb1 於 46127ns PASS，public_first_point_tb 的 tb1 於 46342ns PASS。保留既有 timescale／短權重檔讀取警告，不宣稱完整官方 golden、整張影像、運算中途 reset 或效能已通過。

### 問題 20：config_sent 是什麼意思？

使用者問「config sent 代表的意義是什麼」。它記錄本張影像的配置通知已送出，不是權重收齊或卷積完成。reset 為 0；在送出配置的上升沿，config_sent 與配置資料／valid 一起透過 nonblocking 更新，之後保持 1。合法配置用埠 1／2 通知 K/W；找不到合法條碼時則送 0/0 並 finish，這個通知也會設 config_sent。!config_sent 防止重複送配置，config_sent 作為結果分支的階段限制；結果何時可送仍由 mac_result_valid 決定。

### OUTPUT 填空原始錯誤與編譯結果（2026-11-09）

使用者填 OUTPUT 1 為 mac_result_valid、OUTPUT 2 為 mac_result，兩處經程式檢視正確。OUTPUT 3 已使用正確的 row-major 公式，但原始答案的座標名稱不存在：

```verilog
o_out_addr1 <= 64 * mac_result_row + mac_result_col;
```

實際執行 public_first_output_tb 的 tb1 編譯，core.v 第 773 行出現兩個 Unable to bind wire/reg/memory 錯誤，分別是 mac_result_row 與 mac_result_col；elaboration 失敗，尚未執行 vvp，不能標記輸出 PASS，也不是先前缺少 valid 的 46248.5ns 模擬失敗。

目前已宣告的座標是六位元 mac_output_row／mac_output_col，兩者固定為 0。可以保留公式，改用這兩個既有訊號；本步只送 (0,0)，直接填 12'd0 亦符合本步範圍。不需要另外新增兩個沒有驅動值的 mac_result_* 訊號來消除編譯錯誤。RTL 留給使用者修正，修正後才重跑輸出驗證。

### 問題 21：config_sent 與卷積輸出為什麼有關？

使用者問「為什麼是這麼遠的參數控制，卷積運算輸出跟 config_sent 的關聯是什麼？」config_sent 是暫存旗標，不是卷積算術參數。配置與結果共用輸出埠，因此 config_sent && mac_result_valid 明確要求「先配置、後結果」；程式碼行數距離不決定硬體關聯。

目前正常流程的權重接收已要求 config_sent=1，權重收齊後才啟動 MAC，所以正常出現 mac_result_valid 時，config_sent 已經為 1。在結果輸出端再檢查它屬於重複的階段限制，不是乘加、取整或 clamp 正確性的必要算術條件；不能把它解釋成收到配置就代表結果完成。

### OUTPUT 修正後六模式實測（2026-11-09）

使用者保留線性位址公式，將未宣告的名稱改為目前已宣告的輸出座標：

```verilog
o_out_addr1 <= 64 * mac_output_row + mac_output_col;
```

兩個座標目前固定為 0。三處 OUTPUT 均正確；沒有新增多餘訊號，也沒有加入整張影像迴圈。本輪執行 public_first_output_tb 的 tb1～tb6，全部 PASS：

| 模式 | 第一點輸出 | 結束時間 |
| --- | --- | --- |
| tb1：K3/W4 | PASS | 46342ns |
| tb2：K3/W8 | PASS | 46342ns |
| tb3：K4/W4 | PASS | 46462ns |
| tb4：K4/W8 | PASS | 46502ns |
| tb5：K5/W4 | PASS | 46552ns |
| tb6：K5/W8 | PASS | 46552ns |

正式配置／權重／影像輸入無 force；每種模式都驗證內部獨立 sum／結果、下一個上升沿的埠 1 輸出、位址 0、valid 一拍、資料與位址保持、20 拍不重送，以及官方 TB 捕捉 output_writes=1、out_mem[0] 符合獨立參考。影像保持且 finish=0。本輪無編輯器診斷錯誤；既有 timescale／短權重檔讀取警告仍在。

這是單點輸出完成，不是官方完整測試通過；仍未比較官方 golden、驗證正式卷積方向、整張影像／最後 finish、運算中途 reset、gate 或效能。原先 X 框架失敗與未宣告名稱的編譯錯誤保留在前文，供日後複習。

## 第十一小步：共用輸出座標控制器

### 問題 22：什麼時候前進到下一點？

使用者四題回答全部正確：

| 問題 | 使用者回答 |
| --- | --- |
| 哪個事件表示這一點算完？ | mac_result_valid |
| 還沒到列尾？ | row 不變，col + 1 |
| 已到列尾但還沒結束？ | row + 1，col = 0 |
| 哪個座標是最後一點？ | row == 63 且 col == 63 |

先前使用者問「第二點、最後一點也要各自有旗標嗎？」不需要。first_point_started 是先前限制單點的設計；現在移除，由一組共用狀態與座標記錄進度，不替 4096 點各設一個旗標。mac_busy 仍只表示 MAC 當下是否工作，不獨自負責下一點的排程。

### 框架與本次六處填空

```text
WAIT：等影像、權重與掃描交接完成
    -> START：允許 MAC 接受一次 start
    -> RUN：等這一點結果
         -> 非最後點：更新座標 -> START
         -> 最後點：DONE，不再啟動
```

mac_output_row／mac_output_col 改成由控制器保存的 reg，reset 為 (0,0)。mac_start 限制於 POINT_START；接受 start 後進 POINT_RUN，避免 mac_busy 剛清零時就重算舊座標。本次只保留以下六個 TODO POINT；已完成的 OUTPUT 移除 TODO 標籤，保留說明註解。

| 填空 | 要決定的內容 |
| --- | --- |
| POINT 1 | 本點結果完成事件 |
| POINT 2 | 是否最後一點 |
| POINT 3 | 是否本列最後一欄 |
| POINT 4 | 換列後的 row |
| POINT 5 | 換列後的 col |
| POINT 6 | 未換列時的下一個 col |

### 為什麼當拍輸出不會拿到下一點座標？

- E0：MAC 處理最後一項，透過 nonblocking 更新 mac_result 與 mac_result_valid。
- E1：輸出 always 與控制器同時讀到完成事件。輸出讀舊座標，控制器安排更新座標並回 START；兩者的 <= 都在取值後才更新。
- E2：下一點才接受 start；若 E1 進 DONE，則 E2 拉高 finish，且輸出 valid 已清零。

因此最後一筆先送出，再 finish；不在 MAC 寫出結果的 E0 就直接結束。

另補記使用者問「else if (mac_result_valid) 會出錯嗎？」在目前正常可達路徑不會僅因移除 config_sent 檢查而出錯，因為權重接收與啟動流程已保證先送配置。config_sent 在此是重複的階段限制，不是卷積正確性的必要算術條件。

### 測試調整與框架版本實測

auto_first_point_tb、public_first_point_tb、public_first_output_tb 改成第一點的前段驗證，檢查後主動結束或 reset，不再要求後續 20 拍永遠不能啟動。前文六模式「20 拍不重送」是舊單次控制器的歷史結果，不能拿來限制現在應繼續運算的新設計。

新增 public_image_walk_tb，沿用官方影像／條碼／權重輸入，沒有 force。目標檢查 4096 次 start／結果／埠 1 輸出、位址 0～4095、每點 tap 請求與回應數量、計算期間座標保持、獨立整數 row-major sum／取整／clamp、影像不變，以及最後一筆被官方 TB 捕捉後才 finish。finish 上升後先檢查並結束 wrapper，不讓官方 TB 下一個負緣的完整 golden 比對混成此測試結果；這不是官方 golden 驗收，也尚未驗證 DONE 之後長時間保持或運算中途 reset。

本輪結果：

| 測試 | 結果 |
| --- | --- |
| point_mac_tb | 建立框架後 13 案例 PASS，4600ns |
| auto_first_point_tb | 改版後六模式前段 PASS，556350ns |
| sram_handoff_tb | 37 單點／609 tap PASS，113050ns |
| public_first_point_tb，tb1 | 第一點前段 PASS，46251.5ns |
| public_first_output_tb，tb1／tb2 | 第一筆輸出前段 PASS，各 46257ns |
| public_first_output_tb，tb3／tb4 | 第一筆輸出前段 PASS，46377／46417ns |
| public_first_output_tb，tb5／tb6 | 第一筆輸出前段 PASS，各 46467ns |
| public_image_walk_tb，tb1 | 預期 FAIL：47157.5ns，第一筆後未前進，提示填 TODO POINT 1 |

建立框架時條件仍為 1'bx，if 不會進入完成分支，所以第一點能輸出、但控制器留在 RUN。這是當時待填框架的預期失敗，不能記成整張影像 PASS；第二點之後與 finish 分支的測試路徑也還沒跑到。當輪編輯器診斷無錯誤；既有 timescale／短權重檔讀取警告仍在。

在 1151_hw3/01_RTL 執行：

```sh
iverilog -g2012 -Wall -Dtb1 -s public_image_walk_tb \
    -o /tmp/test_public_image_walk_tb1.vvp ../00_TESTBED/testbench.v \
    ../local_tests/test_barcode_start.v core.v ../sram_4096x8/sram_4096x8.v \
    && vvp /tmp/test_public_image_walk_tb1.vvp
```

當時下一步是由使用者填完六處 POINT，再重跑測試。使用者已填完並修正座標判斷，後續實測見第十二小步；串接與跨拍時序另見 [獨立 pipeline 筆記](phase_06_point_tap_pipeline.md)。

## 第十二小步：整張影像與官方 Golden 實測

本輪沒有修改 RTL，直接驗證使用者完成的 POINT 控制器。先跑 public_image_walk_tb，再以官方 testbed 作頂層直接執行，不使用提早結束的 Wrapper。

### 獨立整張影像驗證

| 模式 | 結果 | Wrapper 結束時間 |
| --- | --- | --- |
| tb1：K3/W4 | PASS | 816718.5ns |
| tb2：K3/W8 | PASS | 816718.5ns |
| tb3：K4/W4 | PASS | 1377478.5ns |
| tb4：K4/W8 | PASS | 1377518.5ns |
| tb5：K5/W4 | PASS | 2097038.5ns |
| tb6：K5/W8 | PASS | 2097038.5ns |

各模式無 force，皆使用正式影像／條碼／權重輸入；4096 次 start／結果／埠 1 輸出、位址 0～4095、每點 tap 握手數、計算期間座標保持、獨立 row-major sum／取整結果、來源影像保持與最後一筆輸出後才 finish，全部通過。這表示內層 tap 回圈與外層輸出點回圈已串接成功，不再只停留於第一點。

### 官方完整驗證

| 模式 | 結果筆數 | 官方 TB 顯示的 Execution cycles | 比對結果 |
| --- | --- | --- | --- |
| tb0：非法條碼，K0/W0 | 不執行卷積 | 未顯示 | ALL DATA PASS，SPEC Error 0 |
| tb1：K3/W4 | 4096 | 158224 | ALL DATA PASS，SPEC Error 0 |
| tb2：K3/W8 | 4096 | 158224 | ALL DATA PASS，SPEC Error 0 |
| tb3：K4/W4 | 4096 | 270376 | ALL DATA PASS，SPEC Error 0 |
| tb4：K4/W8 | 4096 | 270384 | ALL DATA PASS，SPEC Error 0 |
| tb5：K5/W4 | 4096 | 414288 | ALL DATA PASS，SPEC Error 0 |
| tb6：K5/W8 | 4096 | 414288 | ALL DATA PASS，SPEC Error 0 |

本輪六組合法模式確實跑到官方完整 golden 比對，不再只有 Wrapper PASS。現行來源位置、權重走訪順序、padding 與算術結果對這六組公開資料皆符合答案；這不是所有可能輸入或隱藏測資的形式證明。Execution cycles 是官方 RTL TB 的原始計數，不是 synthesis／gate timing，也不是面積、功率或最終評分數據。

在 1151_hw3/01_RTL 執行單一官方案例：

```sh
iverilog -g2012 -Wall -Dtb1 -s testbed -o /tmp/test_official_full_tb1.vvp \
    ../00_TESTBED/testbench.v core.v ../sram_4096x8/sram_4096x8.v \
    && vvp /tmp/test_official_full_tb1.vvp
```

將 tb1 改為 tb0～tb6 可切換案例。既有短權重檔讀取與繼承 timescale 警告仍在，本輪未修改官方 TB。

### 當時規劃的下一小步：運算中途 Reset／恢復

先驗證等待 reader 回應、MAC 累加途中及兩個輸出點交接時 reset，能否清除 pending／busy／控制狀態、停止舊交易，並在重新載入影像與權重後從 (0,0) 正確恢復。後續執行結果見第十三小步；此規劃保留為開發歷程。

## 第十三小步：運算中途 Reset／跨模式恢復

### 測試方式

在既有 [測試檔案](../1151_hw3/local_tests/test_barcode_start.v) 新增 integrated_reset_tb。官方 testbed 的 driver 與配置／結果檢查是一次性的 initial 流程，不會在第二次 reset 自動重新送完整影像，因此這一步使用獨立 driver／monitor，直接例化 core，讀取官方影像／權重／golden 檔；未修改官方 TB、未 force 內部訊號、未修改 RTL。

每一組先載入來源模式，在指定時機中斷；接著重新載入另一個 K/W 模式，從地址 0 起逐筆驗證全部 4096 點。恢復後資料不同，可檢查是否誤用舊影像、舊權重或舊座標。

| 原模式 → 恢復模式 | reset 時機 | reset 前實際觀察 | 結果 |
| --- | --- | --- | --- |
| tb1 K3/W4 → tb6 K5/W8 | reader READ，pending=1 | 已輸出 1 點，term index=3 | PASS |
| tb2 K3/W8 → tb5 K5/W4 | MAC 累加途中 | term index=5，sum=-990 | PASS |
| tb3 K4/W4 → tb4 K4/W8 | 兩點交接，POINT_START 且 mac_start=1 | 已輸出 1 點，下一點尚未接受 start | PASS |
| tb4 K4/W8 → tb3 K4/W4 | reader READ，pending=1 | 已輸出 1 點，term index=4 | PASS |
| tb5 K5/W4 → tb2 K3/W8 | MAC 累加途中 | term index=13，sum=8880 | PASS |
| tb6 K5/W8 → tb1 K3/W4 | 兩點交接，POINT_START 且 mac_start=1 | 已輸出 1 點，下一點尚未接受 start | PASS |

### Reset 應清掉什麼？

reset 刻意不對齊 clock edge；中斷點在上升沿後 0.5ns，拉低 reset 後 0.25ns 就檢查，尚未等到下一個 clock edge。主要檢查：

- POINT 回 WAIT，輸出座標回 (0,0)。
- mac_busy、tap_pending、mac_result_valid、sum、term index、tap 座標歸零。
- reader 回 IDLE，pixel_valid 清零；沒有舊回應留給新運算使用。
- image_loaded、weights_loaded、config_sent 與 loader／scanner pending 清零。
- 外部輸出資料／地址／valid／finish 歸零；SRAM CEN／WEN 禁用寫入與讀取。
- reset 解除但尚未送新資料的四拍內，不 start、不讀 SRAM、不送結果或 finish。

**SRAM 本體不應被 reset 清空。** 測試在 reset 前保存全 4096 bytes 快照，reset 後確認保持不變；之後必須透過正式輸入重新寫入新影像，不能因 SRAM 還有資料就跳過載入。weight_mem 也不必在 reset 時逐項清空，而是先清 weights_loaded，再確認新一輪所需的每項權重都被正確覆寫。

### 恢復後與 DONE 檢查

六個恢復模式各檢查一次配置、正確權重握手次數與每筆權重、新影像全數載入、4096 次循序 start／MAC 結果／輸出、每筆地址與官方 golden，以及 finish 不可提早。恢復後合計 24576 筆結果全數通過；完整運算後 SRAM 影像仍保持不變。

每輪 finish 後再觀察 20 拍：finish 保持 1、輸出 valid 為 0、結果資料與地址 4095 保持、POINT_DONE 不變，不再啟動 MAC、不提出 tap 請求、不啟用 SRAM，且輸入 ready 保持 0。下一輪測試也會從這個 DONE 狀態再次 reset，檢查 finish 能清除並重新開始。

### 原始測試失敗與修正

第一輪在 33798ns 明確 FAIL：Reset interruption coverage timeout, phase=0。原因是測試在權重收齊後只給 1000 拍等待指定中斷點，但當時 scan_done 還可能未成立；權重早到，不等於完整條碼掃描已結束。這是測試等待預算不足，不是以修改 RTL 掩蓋錯誤。

只將指定中斷點的等待上限改為 6000 拍，並在 timeout 顯示 scan_done／start／output 計數；重跑相同六組測試後全數 PASS，結束於 8861980.5ns。全域 watchdog 為 12ms，避免無限等待。編輯器診斷無錯誤，僅有既有 timescale 繼承警告。

在 1151_hw3/01_RTL 執行，不需編入官方 testbench 或指定 tbN：

```sh
iverilog -g2012 -Wall -s integrated_reset_tb -o /tmp/test_integrated_reset.vvp \
    ../local_tests/test_barcode_start.v core.v ../sram_4096x8/sram_4096x8.v \
    && vvp /tmp/test_integrated_reset.vvp
```

### 本步界線與後續

這是三種指定中斷時機、六組跨模式恢復的本機模擬，不是任意 reset 相位的窮舉。例如 reader CAPTURE 或 pixel_valid 剛產生的窗口沒有另外逐一注入 reset；20 拍 DONE 也不是無限時間的形式證明。本步已完成，不為此直接修改 RTL 或運算架構。

下一階段先確認課程環境的完整回歸與 lint／合成前置條件；目前尚未執行課程 VCS、SpyGlass、Design Compiler、gate／SDF 或面積效能驗收。

## 快速複習

- tap 是視窗中的一項取樣，不是一個完整輸出；K3 的一個輸出需九個 tap。
- MAC 是乘法累加；reader 取得 pixel，MAC 才使用對應 weight 做運算。
- ready 表示能接受新請求，不表示正在處理；case 選分支由 state 決定，不由 valid 決定。
- 只有上升沿 valid && ready 才算接受；valid=1/ready=0 時保持請求，握手成功後才標記 pending=1。
- padding 是影像外的有效零 pixel，不讀該項 SRAM、不跳過本項，仍等 MAC 消化後才前進。
- pixel 左補零轉 signed，保留 0～255，同時與負權重安全相乘。
- W4 取高四位、右補四個 0，把分子乘以 16，統一成分母 128；實際 weight 不變。
- mac_start 開始一個輸出，mac_pixel_valid 完成一項，mac_result_valid 通知新結果；三者不是同一事件。
- 本項回來前保持 weight index；只有有效項目才累加並前進，padding 零也算一項。
- tap_row／tap_col 與 weight index 同時在 MAC 消化回應時前進；到列尾才換列，每次 start 回到 (0,0)。
- 最後一項使用 mac_next_sum 取整，不使用 <= 尚未更新的舊 mac_sum。
- mac_result 只保存最近一筆結果；valid 回零不清資料，也不表示已寫入 SRAM 或正式輸出。
- 六處 POINT 已由使用者填完並修正，整張影像獨立測試六模式、官方 tb0～tb6，以及六組跨模式 reset／恢復皆 PASS；每輪 DONE 保持 20 拍亦 PASS。課程環境回歸與後端驗證仍未完成。
- scan 用 LSB 找條碼，不做卷積；權重收齊不等於掃描完成，需等 scan_done 才能交接 SRAM。
- tap_sram_owned 是控制權，tap_sram_cen 才是本拍是否讀取；有控制權不代表每拍都啟用 SRAM。
- mac_busy=0 只代表現在沒在算；舊版 first_point_started 已由共用 WAIT／START／RUN／DONE 控制器取代，不需要每點各設旗標。