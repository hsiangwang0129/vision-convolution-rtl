# Phase 06：POINT、Tap、Reader 與 MAC 如何串接

本筆記獨立整理「選哪一個輸出點 → 處理該點所有 tap → 輸出結果 → 下一點」的完整控制與資料路徑。開發歷程與其他問答保留在 [Phase 06 主筆記](phase_06_convolution.md)。

依據目前 [core.v](../1151_hw3/01_RTL/core.v) 說明。使用者已修正六處 POINT 填空；整張影像獨立測試六模式、官方 testbed 的 tb0～tb6，以及後續 integrated_reset_tb 的六組跨模式恢復皆已實測 PASS。Reset 測試涵蓋 reader READ／MAC 非零累加途中／兩點交接，恢復後合計 24576 筆 golden 結果與每輪 20 拍 DONE 保持，詳細數據見 [Phase 06 主筆記](phase_06_convolution.md)。本筆記圖表仍是對 RTL 的時序解釋，不代表所有 reset 相位、隱藏測資或後端時序已驗收。

## 1. 先分清楚三種座標

| 訊號 | 代表什麼 | 何時前進 |
| --- | --- | --- |
| mac_output_row／mac_output_col | 正在計算哪個輸出點，範圍各為 0～63 | 這一點的完整 MAC 結果完成後 |
| tap_row／tap_col | 這個輸出點的 K×K 視窗內，正在處理哪一項 | MAC 消化一筆有效 pixel 後；最後一項完成時不再前進 |
| tap_location[11:0] | 目前這項 tap 對應到的來源影像線性地址 | 由上述兩組座標與 padding 組合計算 |

輸出點的線性地址是 row × 64 + col；它不是該點每項 tap 都會讀取的同一個來源地址。影像外的 tap 直接提供零，不使用 tap_location[11:0] 讀 SRAM。

核心觀念：**POINT 決定視窗放在哪裡；tap 決定視窗內走到哪一格；reader 取得該格的 pixel；MAC 使用對應 weight 累加。**

## 2. 全部不是循序呼叫，而是同時運作的硬體

各個 posedge always 在同一個上升沿，根據更新前的狀態與訊號決定本次動作。不是先執行完整 POINT always，再「進入」MAC always，最後「跳回」POINT。

- assign 與組合函式：輸入改變，組合結果就重新計算，不必等下一個 clock，也不是只呼叫一次。
- posedge always 裡的 <=：在上升沿讀取舊值，安排暫存器稍後更新；同一上升沿其他 always 不會直接讀到這次 <= 的新值。
- 跨區塊依靠訊號與狀態連接，不靠程式碼在檔案中的前後順序。

```mermaid
flowchart TD
    POINT["POINT 控制器：輸出座標與狀態"] -->|mac_start| MAC["MAC：累加、term index、tap 座標"]
    MAC -->|mac_result_valid| POINT
    POINT -->|mac_output_row / mac_output_col| LOC["source_pixel_location"]
    MAC -->|tap_row / tap_col| LOC
    LOC -->|inside_image / source_addr| READER["source_pixel_reader"]
    MAC -->|mac_busy| REQUEST["請求閘控與 tap_pending"]
    REQUEST -->|tap_request_valid| READER
    READER -->|tap_request_ready| REQUEST
    READER -->|CEN / address| SRAM["來源影像 SRAM"]
    SRAM -->|Q| READER
    READER -->|pixel_valid / pixel_data| RESPONSE["mac_pixel_valid = tap_pixel_valid AND tap_pending"]
    RESPONSE --> MAC
    WEIGHT["weight_mem 依 mac_term_index 選取"] --> MAC
    MAC -->|mac_result / mac_result_valid| OUTPUT["輸出埠 always"]
    POINT -->|目前輸出座標| OUTPUT
```

圖中 reader 的 SRAM 控制還需經過 core 的 mux；取得控制權不表示每拍都讀取 SRAM。

### 2.1 啟動條件相依圖：為什麼現在能 start？

箭頭表示右側訊號依賴左側條件，不表示軟體呼叫順序。標示 AND 的節點，所有輸入都成立才會成立；標示「上升沿」的箭頭才會更新暫存器。

```mermaid
flowchart TD
    SCAN_INPUTS["read_finished = 1<br/>read_pending = 0<br/>pixel_valid = 0<br/>candidate_valid = 0"] --> SCAN["AND → scan_done<br/>掃描與尾端管線都結束"]
    RESET["i_rst_n = 1<br/>解除 reset"] --> OWN["AND → tap_sram_owned<br/>允許卷積使用來源 SRAM"]
    IMAGE["image_loaded = 1<br/>影像已載入"] --> OWN
    WEIGHTS["weights_loaded = 1<br/>權重已收齊"] --> OWN
    SCAN --> OWN
    OWN --> WAIT_GATE["AND：WAIT 的離開條件"]
    TOTAL["weight_total != 0<br/>合法模式的項數"] --> WAIT_GATE
    WAIT["point_state = POINT_WAIT"] --> WAIT_GATE
    WAIT_GATE -->|上升沿| START_STATE["point_state = POINT_START"]
    START_STATE --> START_GATE["AND → mac_start"]
    OWN --> START_GATE
    RESET --> START_GATE
    TOTAL --> START_GATE
    IDLE["mac_busy = 0<br/>MAC 沒在算其他點"] --> START_GATE
    START_GATE --> ACCEPT["AND：接受 start 的條件"]
    WEIGHTS --> ACCEPT
    TOTAL --> ACCEPT
    ACCEPT -->|上升沿：POINT 更新| RUN["point_state = POINT_RUN<br/>等待本點結果"]
    ACCEPT -->|同一上升沿：MAC 更新| INIT["mac_busy = 1<br/>sum、index、tap 歸零<br/>輸出座標保持"]
```

讀法：先追 scan_done，再追 tap_sram_owned，最後追 mac_start。POINT_START 只是啟動條件之一，不是無條件呼叫 MAC。後續點由 RUN 回 START，不需要每點重走 WAIT；但 mac_start 仍會重新檢查控制權、busy 與有效項數。

### 2.2 座標與 Tap 相依圖：現在到底在讀哪一格？

實線是座標／pixel／數值的相依路徑；虛線是允許動作或通知完成的控制路徑。request 被接受與 pixel 被消化是不同事件。

```mermaid
flowchart TD
    OUT_COORD["mac_output_row / mac_output_col<br/>整個輸出點算完以前保持不變"] --> LOCATION["source_pixel_location<br/>src = 輸出座標 + tap 座標 - padding"]
    TAP_COORD["tap_row / tap_col<br/>目前視窗內的項目"] --> LOCATION
    KERNEL["mac_kernel_size<br/>決定 padding 與視窗大小"] --> LOCATION
    LOCATION --> LOC_RESULT["tap_location<br/>inside_image 與來源地址"]
    LOC_RESULT --> READER["reader 接受請求<br/>影像內讀 SRAM；影像外回傳零"]
    REQUEST["tap_request_valid<br/>reset 已解除、有 SRAM 控制權<br/>MAC busy、沒有 pending"] -.-> READER
    READY["tap_request_ready<br/>reader 在 IDLE 且 reset 已解除"] -.-> READER
    READER -.->|上升沿：valid AND ready| PENDING["tap_pending = 1<br/>tap 與 weight index 此時不前進"]
    READER --> PIXEL["tap_pixel_data / tap_pixel_valid<br/>經過 reader 的跨拍處理後回傳"]
    PIXEL --> VALID["mac_pixel_valid<br/>tap_pixel_valid AND tap_pending"]
    PENDING -.-> VALID
    PIXEL --> PRODUCT["mac_product<br/>pixel 乘以對應 weight"]
    INDEX["mac_term_index"] --> WEIGHT["weight_mem 目前這一項"]
    WEIGHT --> PRODUCT
    PRODUCT --> NEXT_SUM["mac_next_sum<br/>mac_sum 加本項乘積"]
    SUM["mac_sum<br/>目前保存的累加值"] --> NEXT_SUM
    NEXT_SUM --> CONSUME["上升沿：MAC busy 且 mac_pixel_valid<br/>mac_sum 寫入 mac_next_sum"]
    VALID -.-> CONSUME
    CONSUME -.-> CLEAR["tap_pending 清零"]
    CONSUME --> LAST{"index 是否為最後一項？"}
    LAST -->|否：同一上升沿更新| ADVANCE["tap 座標前進<br/>mac_term_index 加一"]
    ADVANCE --> TAP_COORD
    ADVANCE --> INDEX
    CONSUME --> SUM
    LAST -->|是：同一上升沿更新| RESULT["mac_result 取整並 clamp<br/>mac_result_valid = 1<br/>mac_busy = 0"]
    RESULT -.->|下一上升沿，POINT 看到 valid| POINT_NEXT["非最後輸出點：更新輸出座標<br/>回 START，下一次接受 start 時<br/>才將 tap、index、sum 歸零"]
    POINT_NEXT --> OUT_COORD
```

這張圖的兩個回圈就是兩層控制：小回圈是「pixel 回來 → 累加 → 下一個 tap」；大回圈是「整點完成 → 下一個輸出座標 → 再啟動」。最後輸出點走 DONE，不走圖中的非最後點分支。

其中 mac_sum、tap、index 與 POINT 狀態都是暫存器，回圈必須跨上升沿更新，不是零延遲的組合迴圈。MAC 要有有效 pixel 回應才累加，不能因組合乘積改變就自行累加。

### 2.3 跨區塊時序圖：完成 (0,0) 後，誰先看到什麼？

下圖以 K=3、由 (0,0) 前進到 (0,1) 為例。E0／E1／E2 是連續上升沿；每個區塊在同一上升沿都讀更新前的值。

```mermaid
sequenceDiagram
    participant P as POINT 控制器
    participant M as MAC 與 Tap 暫存器
    participant R as Reader 與 SRAM
    participant O as 輸出埠 always
    Note over P,O: 已接受第一點 start：輸出座標 (0,0)、POINT_RUN、MAC busy
    loop 前八項 tap，各項可能跨多拍
        M->>R: 提出目前座標與 tap 對應的來源請求
        R-->>M: 回傳有效 pixel；padding 也算一項
        M->>M: 有效回應上升沿：累加、tap/index 前進
    end
    M->>R: 提出第九項，index=8、tap=(2,2)
    R-->>M: 第九項有效 pixel
    Note over P,O: E0：MAC 消化最後一項；其他 always 此時仍看到 result_valid=0
    M->>M: 安排 result 更新、result_valid=1、busy=0
    Note over P,O: E0 後：座標仍是 (0,0)，POINT_RUN 讓 mac_start 保持 0
    Note over P,O: E1：各區塊都看到 result_valid=1 與舊座標 (0,0)
    par POINT 更新
        P->>P: 安排輸出座標變 (0,1)、狀態變 POINT_START
    and 輸出更新
        O->>O: 安排本點結果送到地址 0、out_valid1=1
    and MAC 更新
        M->>M: 安排 result_valid=0
    end
    Note over P,O: E1 後：新座標 (0,1)、POINT_START、busy=0，mac_start 成立
    Note over P,O: E2：POINT 與 MAC 同時接受下一點 start
    par POINT 更新
        P->>P: 安排進 POINT_RUN
    and MAC 初始化
        M->>M: 安排 busy=1；tap/index/sum 歸零
    and 輸出更新
        O->>O: 安排 out_valid1=0
    end
    Note over P,R: E2 後：新輸出座標加上 tap=(0,0)，形成下一個來源位置
    M->>R: 之後的請求接受上升沿，開始 (0,1) 的第一項
```

關鍵不是「POINT 先換座標，輸出再讀新座標」，而是 E1 的兩個區塊一起讀舊座標、各自安排更新。完成通知只需維持一拍，POINT 與輸出埠仍能在同一上升沿接收到。

## 3. 第一點何時能開始？

### 3.1 先確認來源影像 SRAM 可以交接

```verilog
assign scan_done = read_finished && !read_pending &&
                   !pixel_valid && !candidate_valid;
assign tap_sram_owned = i_rst_n && image_loaded && weights_loaded && scan_done;
```

| 條件 | 意義 |
| --- | --- |
| i_rst_n | reset 已解除；0 時不允許工作 |
| image_loaded | 全部 4096 個來源 pixel 已寫入 SRAM |
| weights_loaded | 本模式需要的全部權重已接收 |
| read_finished | 條碼掃描已送出最後一個影像讀取地址 |
| !read_pending | 沒有仍待回來的掃描讀取 |
| !pixel_valid | 沒有仍待掃描邏輯處理的有效 pixel |
| !candidate_valid | 沒有仍待判定的條碼 candidate |
| scan_done | 掃描的讀取與後續管線資料都已處理完 |
| tap_sram_owned | 來源 SRAM 現在可以交給卷積 reader |

條碼掃描是用影像 LSB 找配置，不是做卷積。不能只看 weights_loaded 或 read_finished 就搶走 SRAM。

### 3.2 WAIT 進入 START

```verilog
POINT_WAIT: begin
    if (tap_sram_owned && weight_total != 5'd0)
        point_state <= POINT_START;
end
```

weight_total 是本點應累加的項數：K3 → 9、K4 → 16、K5 → 25；不支援的模式為 0。非零檢查避免沒有有效模式時啟動。

reset 將 mac_output_row／mac_output_col 設成 (0,0)，所以第一次 START 對應第一個輸出點。

### 3.3 START 狀態讓 mac_start 成立

```verilog
assign mac_start = i_rst_n && tap_sram_owned && !mac_busy &&
                   (weight_total != 5'd0) && point_state == POINT_START;
```

| 條件 | 意義 |
| --- | --- |
| i_rst_n | 不在 reset 中 |
| tap_sram_owned | 影像、權重與 SRAM 交接都準備好 |
| !mac_busy | MAC 沒有正在處理另一個輸出點 |
| weight_total != 0 | 目前模式有合法的運算項數 |
| point_state == POINT_START | 控制器明確允許啟動這一點 |

mac_busy=0 不等於「應立刻重算」。POINT_START 才是啟動許可；POINT_RUN 即使看見 MAC 剛完成、busy 已清零，也不會直接重新啟動舊座標。

### 3.4 在同一個上升沿，控制器與 MAC 各自接受啟動

POINT 控制器：

```verilog
if (mac_start && weights_loaded && weight_total != 5'd0)
    point_state <= POINT_RUN;
```

MAC 在 !mac_busy 分支使用相同的接受條件：

```verilog
if (mac_start && weights_loaded && weight_total != 5'd0) begin
    mac_busy <= 1'b1;
    mac_term_index <= 5'd0;
    mac_sum <= 21'sd0;
    tap_row <= 3'd0;
    tap_col <= 3'd0;
end
```

這一個上升沿之後，POINT 在 RUN 等待；MAC 則從 tap (0,0)、weight index 0、sum 0 開始。輸出座標不會被這段清零，因為它應保留控制器選好的位置。

weights_loaded 與 weight_total 的檢查在正常流程部分重複，但意思仍是「接受 start 時資料與模式必須有效」。

## 4. 輸出座標如何真正影響讀取地址？

直接接線如下：

```verilog
assign tap_location = source_pixel_location(
    mac_output_row, mac_output_col, mac_kernel_size, tap_row, tap_col
);
```

函式內部的核心運算：

```verilog
src_row = output_row_signed + kernel_row_signed - pad_signed;
src_col = output_col_signed + kernel_col_signed - pad_signed;
```

目前實作 K3／K4 的 padding 為 1，K5 為 2；使用 signed 座標才能表示 -1、-2 等影像外位置。函式確認兩軸都在 0～63，才組合來源地址：

```verilog
source_addr = {src_row[5:0], src_col[5:0]};
source_pixel_location = {inside_image, source_addr};
```

對 64 欄影像而言，串接六位元 row／col 等價於 row × 64 + col。回傳值最高位是 inside_image，不是地址的一部分。

reader 接收：

```verilog
.i_inside_image (tap_location[12]),
.i_source_addr (tap_location[11:0]),
```

因此 mac_output_col 從 20 改成 21，即使 tap 座標不變，計算出的 src_col 仍會加 1。輸出座標不必直接出現在 reader 的 always 裡，也能透過這條組合接線影響 SRAM 讀取。

注意：source_pixel_location 是函式名稱，不能在函式外直接寫 source_pixel_location[11:6] 當成保存的座標；實際呼叫後的組合結果接在 tap_location。但 POINT 的列尾／最後點判斷應看 mac_output_row／mac_output_col，而不是某項 tap 的來源位置。

## 5. 一項 tap 如何送出、等待並回到 MAC？

### 5.1 沒有未完成項目，才允許請求

```verilog
assign tap_request_valid = i_rst_n && tap_sram_owned && mac_busy && !tap_pending;
```

除了 reset 與控制權以外，mac_busy 要求目前確實有一個輸出點正在計算；!tap_pending 則要求上一項已被 MAC 消化，避免同一項重送。

reader 的 ready：

```verilog
assign o_request_ready = i_rst_n && state == IDLE;
```

**只有上升沿的 tap_request_valid && tap_request_ready 才算接受一項**，不是 valid 一高就立刻算送出。接受後 core 設 tap_pending=1；tap 與 weight index 此時還不前進。

### 5.2 影像內：reader 讀取並擷取同步 SRAM 的 Q

reader 在接受上升沿保存 i_source_addr，接著走 IDLE → READ → CAPTURE → IDLE。

```verilog
assign o_sram_addr = request_addr;
assign o_sram_cen = !(i_rst_n && state == READ);
assign o_sram_wen = 1'b1;
```

CEN 是 active-low，只有 READ 時啟用；WEN=1 表示只讀。core 的 SRAM mux 在 tap_sram_owned=1 時選 tap_sram_cen／tap_sram_addr，讀出的 sram_q 再接成 tap_sram_q 回到 reader。

以 R0 表示接受這項請求的上升沿，正常 SRAM 讀取時序為：

| 上升沿 | 動作 |
| --- | --- |
| R0 | reader 保存來源地址，安排進 READ；core 設 pending=1 |
| R1 | SRAM 讀取保存的地址，Q 在上升沿後更新；reader 安排進 CAPTURE |
| R2 | reader 擷取已更新的 Q，安排 pixel_valid=1、回到 IDLE |
| R3 | MAC 看到有效回應，使用該 pixel 累加，清 pending，非最後項才前進 tap／index |

R0 不是接受後立即取得 SRAM 資料；R2 產生的 registered valid 也要到 R3 才被另一個 posedge always 消化。

### 5.3 影像外：有效的零，不是跳過這一項

若 i_inside_image=0，reader 在 R0 安排 pixel_data=0、pixel_valid=1，不進 READ，仍留在 IDLE；MAC 在 R1 消化這個零。此項不啟用 SRAM，但照樣使用對應權重、計入項數並前進。

### 5.4 回應必須對應到尚未完成的請求

```verilog
assign mac_pixel_valid = tap_pixel_valid && tap_pending;
assign mac_pixel_data = tap_pixel_data;
```

tap_pixel_valid 表示 reader 回傳新資料；tap_pending 表示 core 正在等待這項資料。MAC 只在 mac_busy 且 mac_pixel_valid 時使用 pixel。

pending 的更新規則是：不忙時清零；接受請求時設 1；MAC 消化回應時清零。reader 即使已回 IDLE，只要 pending 還是 1，就不會提早接受下一個 tap。

## 6. MAC 如何保持 pixel、weight 與 tap 配對？

```verilog
assign mac_product = multiply_pixel_weight(
    mac_pixel_data, weight_mem[mac_term_index], mac_precision
);
assign mac_next_sum = accumulate_product(mac_sum, mac_product);
```

mac_precision 根據模式選 W4 或 W8；乘法 helper 將 unsigned pixel 與 signed 權重相乘，累加 helper 做 signed 延伸。乘積與 next_sum 是組合結果，但只有有效回應上升沿才會寫入 mac_sum。

等待 reader 期間，mac_term_index、tap_row／tap_col 都保持不變，因此 pixel 回來時仍搭配同一項 weight。

```verilog
mac_sum <= mac_next_sum;
```

如果不是最後一項，再安排 mac_term_index + 1，並依照 tap_col 是否等於 K-1 決定前進一欄或換列。不是每個 clock 都前進，也不是請求一被接受就前進。

K=3 的索引關係：

| index | tap |
| --- | --- |
| 0／1／2 | (0,0)／(0,1)／(0,2) |
| 3／4／5 | (1,0)／(1,1)／(1,2) |
| 6／7／8 | (2,0)／(2,1)／(2,2) |

最後一項使用 mac_next_sum 產生結果，因為它包含本次最後一個乘積；此時直接使用 mac_sum 會讀到少一項的舊值。

## 7. 完整走一次：輸出 (0,0)，K=3

POINT_START 被接受後，輸出座標固定 (0,0)，tap 從 (0,0) 開始。padding=1：

| index | tap | src_row／src_col | 來源 |
| --- | --- | --- | --- |
| 0 | (0,0) | (-1,-1) | padding 0 |
| 1 | (0,1) | (-1,0) | padding 0 |
| 2 | (0,2) | (-1,1) | padding 0 |
| 3 | (1,0) | (0,-1) | padding 0 |
| 4 | (1,1) | (0,0) | SRAM 地址 0 |
| 5 | (1,2) | (0,1) | SRAM 地址 1 |
| 6 | (2,0) | (1,-1) | padding 0 |
| 7 | (2,1) | (1,0) | SRAM 地址 64 |
| 8 | (2,2) | (1,1) | SRAM 地址 65 |

共有九個有效的 tap 回應，但只有四次 SRAM pixel 讀取。九項處理完以前，POINT 一直留在 RUN，mac_output_row／mac_output_col 不變。

MAC 在 index=8 的有效回應上升沿執行：

```verilog
mac_result <= round_and_clamp(mac_next_sum);
mac_result_valid <= 1'b1;
mac_busy <= 1'b0;
```

這表示「整個輸出點完成」，不是只表示 reader 完成某一項。mac_result 是取整並限制於 0～255 後的輸出 pixel。

## 8. 完成通知如何串回 POINT？

POINT_RUN 使用：

```verilog
if (mac_result_valid) begin
```

控制器看到完成通知後，使用目前的輸出座標決定下一步：

| 目前輸出座標 | 動作 |
| --- | --- |
| row=63 且 col=63 | 進 POINT_DONE，不再 start |
| 非最後點，但 col=63 | row + 1、col=0，回 POINT_START |
| 其他 | row 保持、col + 1，回 POINT_START |

64 欄的最後一欄是 63，不是 7。由 (0,0) 完成後，座標就變成 (0,1)；下一次 start 再把 tap/index/sum 歸零，從新視窗的第一項重新開始。

兩段 always 的雙向控制關係：

```text
POINT -- mac_start -------> MAC：開始這一點
POINT <-- mac_result_valid -- MAC：這一點算完
```

mac_pixel_valid 只推進內層的一項；mac_result_valid 才推進外層的一個輸出點。這是兩層迴圈的硬體實作，不是 always 之間的函式呼叫。

## 9. 同時換座標，為什麼輸出地址不會錯一點？

輸出 always 使用：

```verilog
end else if (config_sent && mac_result_valid) begin
    o_out_data1 <= mac_result;
    o_out_addr1 <= 64 * mac_output_row + mac_output_col;
    o_out_valid1 <= 1'b1;
end
```

config_sent 表示已送出 K/W 配置通知，不代表卷積完成。正常流程先送配置、再接收權重，才可能算出結果，所以此處的 config_sent 是重複的階段限制；結果有效事件仍由 mac_result_valid 決定。

以 E0 表示 (0,0) 的最後一項被 MAC 消化的上升沿：

| 上升沿 | 上升沿前可見狀態 | 本次安排的更新 |
| --- | --- | --- |
| E0 | POINT_RUN、輸出座標 (0,0)、result_valid=0、最後一項有效 | MAC 寫出結果，result_valid=1、busy=0；POINT 尚未前進 |
| E1 | POINT_RUN、輸出座標 (0,0)、result_valid=1 | 輸出 always 送結果到地址 0；POINT 將座標改成 (0,1)、狀態改 START；MAC 將 result_valid 清零 |
| E2 | POINT_START、輸出座標 (0,1)、mac_start=1 | MAC 接受下一點，清 tap/index/sum、busy=1；POINT 進 RUN；輸出 valid 清零 |

E1 的兩個 always 都讀到更新前的 (0,0)。因此輸出使用舊座標，控制器的新座標則供下一點使用，不會把 (0,0) 的結果寫到地址 1。

MAC 每拍預設 mac_result_valid<=0，只有最後一項分支才覆寫成 1，因此完成通知只維持一拍。下一個上升沿其他區塊讀到舊的 1，仍可正確接收通知，不會因為同拍清零而漏掉。

## 10. 最後一點與 finish

輸出點 (63,63) 完成後：

| 上升沿 | 動作 |
| --- | --- |
| E0 | MAC 算完最後一項，產生最後結果與 result_valid |
| E1 | 送出地址 4095 的結果；POINT 進 DONE，但 finish 尚未因新 DONE 而拉高 |
| E2 | 輸出 always 看見 POINT_DONE，設 finish=1；輸出 valid 清零，不再接受下一點 start |

所以順序是「最後結果有效 → 下一拍 finish」，不是算完 MAC 的同一拍就 finish。POINT_DONE 保持 DONE，直到 reset 開始新一輪。

## 11. 本次理解過程與原始錯誤

| 問題或原始寫法 | 對應觀念 |
| --- | --- |
| 「這段只決定下一個輸出 addr，還是下一個要算的位置？」 | 主要排程下一個輸出點；其座標同時影響來源視窗，完成時也用來產生輸出地址 |
| 「輸出座標沒有直接控制 tap，怎麼影響卷積？」 | tap 不需改變走訪順序；函式以輸出座標當視窗基準，再加上 tap 偏移 |
| 「先算 (0,0) 的九項，再跳出往下一點？」 | 沒有跳出 always；MAC 用 result_valid 通知 POINT，POINT 再以 start 啟動下一點 |
| 「所以中間依賴 mac_result_valid 串起來？」 | 正確；完整關係還包含反方向的 mac_start |
| POINT 2 原寫 source_pixel_location[11:6]／[5:0] | 函式名稱不是保存的座標；實際編譯在 POINT 2 報錯，應看 mac_output_row／mac_output_col |
| POINT 3 原寫 source_pixel_location[5:0] == 6'd7 | 除函式使用方式有誤，64 欄的最後一欄應為 63，且應看輸出 col |

上述錯誤已由使用者修正。先前「框架在第一筆後停住」是 X 條件版本的歷史測試結果；後續已實際重跑六種合法模式的整張影像獨立測試與官方 golden，均 PASS，官方非法條碼 tb0 亦 PASS。這次的 PASS 有完整模擬依據，不是只由程式碼或圖表推斷。

## 12. 複習時只看這張表

| 事件／訊號 | 作用層級 | 不代表什麼 |
| --- | --- | --- |
| tap_sram_owned | 允許卷積使用來源 SRAM | 不表示每拍都有 SRAM 讀取 |
| mac_start 被接受 | 開始一個輸出點，清內層運算狀態 | 不是取得一項 pixel，也不是整張影像重新開始 |
| tap_request_valid && tap_request_ready | 接受一項來源請求 | 不表示 pixel 已回來，也不能立刻前進 weight index |
| mac_pixel_valid 且 mac_busy | 消化一項 pixel，做一次累加 | 不表示整個輸出點一定完成 |
| mac_result_valid | 一個輸出點完成，通知 POINT 與輸出埠 | 不表示整張影像已完成 |
| o_out_valid1（結果階段） | 埠 1 上的結果與地址有效 | 和內部 MAC 完成不是同一個上升沿 |
| o_exe_finish（合法配置） | 最後一筆結果已送出，整張影像運算結束 | 不能在第一點或最後一項剛累加時就拉高 |

本筆記描述單一 MAC 依序計算各輸出點的設計；reader 有跨拍狀態，但不是多個輸出點同時在不同級中運算的多點流水線。