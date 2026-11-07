# Phase 02：影像載入與 SRAM 讀回

## 目前開發位置

本階段對應 [開發計畫](plan.md) 的「階段 2：輸入握手與 SRAM 讀回」，是後續 Barcode decoding 的基礎。

本文件保留 Phase 02 的設計與測試紀錄。2026-11-08 最新狀態已完成 Phase 03 RTL 條碼辨識與配置輸出，詳見 [Phase 03 筆記](phase_03_barcode_decoding.md)；權重、卷積及 gate／SDF 仍未驗證。

目前的資料流分成兩段：

1. 載入影像：TB → `i_in_data` → `word_buf` → SRAM，執行寫入。
2. 讀取影像：SRAM → `sram_q` → 後續像素與條碼處理邏輯，執行讀取。

`image_loaded` 表示「整張影像已寫入 SRAM」，不是「整張影像已從 SRAM 讀完」。

## 寫入切換成讀取

目前 [core.v](../1151_hw3/01_RTL/core.v) 透過以下組合接線控制 SRAM：

```verilog
assign sram_cen = !(i_rst_n && (word_pending || image_loaded));
assign sram_wen = !(i_rst_n && word_pending);
assign sram_addr = image_loaded ? read_addr : write_addr;
```

下表假設 reset 已解除，即 `i_rst_n=1`。「最後一次寫入前」指最後一次寫入上升緣之前；「寫入完成後」指該上升緣的非阻塞賦值與組合接線更新穩定之後。

| 訊號 | 最後一次寫入前 | 寫入完成後 |
|---|---|---|
| `word_pending` | 1 | 0 |
| `image_loaded` | 0 | 1 |
| CEN | 0 | 0 |
| WEN | 0，寫入 | 1，讀取 |
| 地址來源 | `write_addr`，4095 | `read_addr`，0 |

最後一次寫入上升緣，SRAM 仍使用更新前的 CEN、WEN、地址與資料，完成地址 4095 的寫入。同一拍，core 安排更新：

```verilog
image_loaded <= 1'b1;
word_pending <= 1'b0;
o_in_ready <= 1'b0;
```

更新後，三條 `assign` 自動產生讀取控制：

- `image_loaded=1` 讓 CEN 保持 0，SRAM 仍啟用。
- `word_pending=0` 讓 WEN 變成 1，不再寫入。
- `image_loaded=1` 讓地址來源改為 `read_addr`。

這是準備好讀取操作；真正的第一次讀取發生在下一個上升緣，Q 隨後更新。

## 兩個地址計數器

`read_addr` 不是載入完成後才重新清為 0，而是 reset 時就清為 0，載入期間一直保持不變。

| 階段 | `write_addr` | `read_addr` |
|---|---|---|
| 載入影像 | 0 → 4095 | 保持 0 |
| 最後一個 byte 寫入完成 | 保持 4095 | 仍是 0 |
| 讀取影像 | 保持 4095 | 0 → 1 → … → 4095 |
| 目前的讀取結尾 | 保持 4095 | 保持 4095，不回繞 |

這顆 SRAM 有 4096 個位置，每個位置存 8 bits，所以地址加 1 就是移到下一個 byte。地址範圍為 0～4095，不需要把 4096 再除以 8。

目前讀完後仍停留在讀取模式，會重複讀取地址 4095；內部 `read_finished` 會停止標記新讀取，確保最後一個像素只產生一次 valid。

## 已完成的驗證

使用的是自製 [test_loader.v](../1151_hw3/local_tests/test_loader.v)，不是官方 `tb0`。

- 接收 32-bit word，最高 byte 先寫，拆成四次 SRAM 寫入。
- 忙碌時不提前接收或覆蓋等待中的下一筆資料。
- 載入 1024 個 word，共 4096 個 byte，並逐筆檢查儲存內容。
- 載入完成後保持 `o_in_ready=0`，切換至 SRAM 讀取模式。
- 從 Q 依序讀回全部 4096 個像素，與載入時的預期資料比較。
- 額外觀察三拍，確認讀取地址保持 4095，不回繞。
- 將上一拍 SRAM Q 的最低位元與保存的地址對齊成 `pixel_valid`、`pixel_addr`、`pixel_lsb`。
- 驗證像素訊號 reset 為零、valid 延遲一拍、地址及 LSB 全部正確，總共只有 4096 筆，沒有提早或重複的 valid。

2026-11-07，Phase 02 本機功能驗證完成，測試在 92207 ns 正常結束。這不代表合成或 gate-level timing 已通過。

在 `1151_hw3` 目錄執行：

```sh
iverilog -g2012 -Wall -s loader_tb \
	-o /tmp/test_loader.vvp \
	local_tests/test_loader.v \
	01_RTL/core.v \
	sram_4096x8/sram_4096x8.v \
	&& vvp /tmp/test_loader.vvp
```

新增檢查的結尾訊息：

```text
PASS: 4096 aligned pixel LSBs; no early or repeated valid
```

現有 `timescale` 繼承警告仍保留；目前 Icarus 指令驗證功能，不是完整的 SRAM timing checks 或 gate-level 驗證。

## 與官方 tb0 的關係

官方 [testbench.v](../1151_hw3/00_TESTBED/testbench.v) 將 `tb0` 定義為非法條碼配置案例，預期 `K=0`、`W=0`，不接收權重、不進行卷積。

`tb0` 是測試案例名稱；`STAGE 1: BARCODE DECODING` 是官方 TB 的驗證階段名稱。它們不等於我們開發計畫中的 Phase 02。

Phase 02 完成時，要讓官方 `tb0` 通過，還缺少完整條碼搜尋及無合法結果的處理：讓 data1、data2 輸出 0，data3、data4 也為 0；valid1、valid2 同步有效一拍，valid3、valid4 保持 0，最後拉起 finish。只有把影像存入及讀出 SRAM，尚不足以通過 `tb0`。這些功能現已於 Phase 03 完成，官方 `tb0` RTL 模擬通過。

因此 Phase 02 當時的進度是：「影像載入與 SRAM 讀回已驗證，準備進入 Barcode decoding」。目前則是「Phase 03 RTL 功能驗證完成」，仍不能宣告 gate-level 通過。

## 後續進度

Phase 02 已整合至 `main`，Phase 03 的 Start C、符號收集、完整候選、高度驗證與外部配置也已完成。

目前先在 `main` 整理 commit／push，不另開 branch 或 PR，Git 操作由使用者執行。下一個開發步驟為 Phase 04 權重接收；內部像素訊號仍不使用作業外部的 `o_out_valid` ports。