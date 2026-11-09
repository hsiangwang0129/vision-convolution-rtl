# Synthesis Library 疑問與解答

## 原始疑問（保留）

所以 target_library 是提供DC可使用的元件庫 DC 根據 target_library, DC 再根據選出的元件透過 link_library 找出定義 但聽你的解釋也有可能是 target_library 提供標準元件
link_library 提供自定義元件的定義
至於定義包含什麼是 timing info function info pin info嗎？

symbol_library	電路圖上元件要畫成什麼樣子	tsmc13.sdb、generic.sdb -> 這邊我看不懂 你在稍後的乘法例子是說 synthetic_library：提供 DesignWare 乘法實作，供合成選用
但這樣的解釋幾乎形同沒有解釋 乘法實作合成選用不就是 target_library 在做的事情嗎 兩者感覺在做一樣的事情

synthetic_library	可使用哪些高階合成運算元件	dw_foundation.sldb，例如加法器、乘法器 接著這個又更模糊了 synthetic_library 也是提供乘法實作 dw_foundation.sldb也是 那差別在哪？？

target_library 提供邏輯閘 flip flop 更底層實作
synthetic_library 提供更高階實作 比如 adder 有分 lookahead adder 和 ４bit adder(類似這樣我理解有錯嗎？)

symbol_library 則是包含形狀 pin 放在哪裡 可以給wire load mode 初步估算

symbol_library 之所以需要是因為 可能選擇相同 syntheic_library 但是不同製程資訊不同是這樣嗎？？

所以整個synthsis實作要怎麼說明 我們用 synology 的EDA DC來優化 並且用 tsmc ...的製程當作映射元件？？

## 整理後的疑問與解答

### Q1. Target Library 與 Link Library 如何分工？

**整理後的疑問：** `target_library` 是否只提供標準元件，而 `link_library` 只提供自訂元件？DC 是否先選出 target 元件，再透過 link 尋找定義？

不是以「標準元件／自訂元件」區分，也不是固定的先後兩步。

- `target_library`：指定技術映射時可使用的目標元件庫。DC 根據功能、時序、面積與約束選擇實作元件。
- `link_library`：指定解析設計中 module／cell reference 時要搜尋的來源，可包含標準元件、SRAM macro、其他設計及 DesignWare library。

兩者可以引用相同的 `.db`，但用途不同。同一份 library 可以同時用來「解析定義」及「選擇映射元件」。

本作業將 `slow.db` 與 SRAM `.db` 列入 target，並透過 `$target_library` 加進 link。RTL 已實例化的 `sram_4096x8` 會連結到 SRAM library cell，而不是重新合成 SRAM 內部電路。

`link_library` 開頭的 `*` 表示先搜尋 DC 記憶體中已載入的設計，不是檔案路徑的萬用字元。

### Q2. Library 裡的「元件定義」包含什麼？

**整理後的疑問：** `.db` 是否包含功能、腳位與時序資訊？

是。技術 library 的 `.db` 通常包含：

- Cell 名稱、pin 名稱與輸入／輸出方向。
- 組合邏輯功能，或循序元件的 clock、reset 與狀態描述。
- Timing arcs、傳播延遲、setup／hold 等時序資訊。
- 輸入電容、transition／capacitance 限制及 cell 面積。
- 視模型內容而定的功耗與 operating conditions 等資訊。

不是每種元件都有完整的內部邏輯描述。例如 SRAM `.db` 主要提供 macro 的介面、面積與時序模型，不等於 SRAM 的 Verilog 讀寫行為模型，也不是實體 layout。

### Q3. Target 已有邏輯元件，為什麼還需要 Synthetic Library？

**整理後的疑問：** 兩者都參與加法或乘法實作，是否功能重複？

兩者處理不同抽象層次：

- `synthetic_library`：提供高階運算的可合成實作與架構選擇，例如參數化的 DesignWare 算術元件。
- `target_library`：提供與特定製程、驅動能力及時序模型相關的實際 library cells，供技術映射使用。

以 `result = a * b` 為例，概念上是：

```text
RTL 的乘法運算
	↓ DC 推導、最佳化，可能選用 DesignWare 實作
乘法電路架構
	↓ 技術映射
目標製程的 XOR、AND、MUX、full-adder 等 library cells
```

標準元件庫可能有 full-adder 等較複雜 cell，但不表示一定有任意位寬的完整乘法器。若提供專用算術 macro，也可能使用該 macro；不能一概說 target 只有基本邏輯閘。

上述是概念分層，不表示 DC 每次都必須依序建立這些獨立階段，也不表示每個 `+` 或 `*` 都一定使用相同的 DesignWare 元件。

### Q4. Synthetic Library 與 dw_foundation.sldb 有什麼差別？

**整理後的疑問：** 兩者都提供高階運算實作，為什麼要分開提？

它們不是兩個競爭的 library：前者是設定項目名稱，後者是該設定指定的 library 檔案。

```tcl
set synthetic_library "dw_foundation.sldb"
```

意思就是「將 DC 的 synthetic library 設定為 `dw_foundation.sldb`」。如同 `target_library` 是設定名稱，`slow.db` 是它指定的檔案之一。

本作業也將 `dw_foundation.sldb` 放進 `link_library`，供相關 reference 的解析使用。同一份檔案可以出現在不同用途的設定中。

### Q5. Carry-Lookahead Adder 與 4-bit Adder 是同一種分類嗎？

**整理後的疑問：** Synthetic library 的高階實作，可否理解為選擇 carry-lookahead adder 或 4-bit adder？

「高階運算可有不同實作架構」這個方向正確，但例子要修正：

- 4-bit／16-bit：描述處理的資料位寬。
- Ripple-carry／carry-lookahead：描述進位的實作架構。

兩者是不同維度，不能當成互斥選項。例如同樣是 16-bit 加法器，可以有不同進位架構，再映射成製程元件；實際選擇取決於工具、可用實作與約束。

### Q6. Symbol Library 是否用來估算 Wire Load 或描述製程？

**整理後的疑問：** Symbol library 包含形狀與 pin 位置，是否能提供線長估算？是否因為不同製程需要不同符號，所以必須設定？

**Symbol library 是 schematic 的顯示資料，不是實體幾何或連線估算模型。**

它描述電路圖上元件的符號、pin 標籤與示意圖座標。這裡的 pin 位置不是晶片上實際 pin 的位置，所以不能拿來估算實體線長、電阻或電容。

| 資料 | 用途 |
| --- | --- |
| Symbol library，例如 `.sdb` | Schematic 畫圖與符號顯示 |
| 技術 library，例如 `.db` | 元件功能、面積、時序與電氣特性 |
| Wire-load model | 在尚未布局時，依 fanout 等資訊估算連線負載 |
| 實體 library／layout 資料 | 實際幾何、pin 位置等，屬於後續實體設計範疇 |

本作業的 wire-load 設定是 `set_wire_load_model -name tsmc13_wl10 -library slow`，不是由 `symbol_library` 提供。

製程專用的 symbol library 可以提供對應 cell 的圖示，generic symbol library 則可提供通用符號；但製程差異造成的延遲、面積等差異由技術 library 描述，不是 symbol library。純文字批次合成不靠 schematic 圖示來決定硬體實作。

### Q7. 如何正確描述本作業的 Synthesis 流程？

**整理後的疑問：** 是否可以說「使用 Synology 的 DC 優化 RTL，再映射至 TSMC 製程」？

公司名稱應為 **Synopsys（新思科技）**，不是 Synology（群暉）。工具名稱是 **Design Compiler，簡稱 DC**。

可使用以下說法：

> 本設計使用 Synopsys Design Compiler，讀入 Verilog RTL 並建立硬體結構，在指定的時脈與 I/O 約束下進行邏輯最佳化與技術映射。算術運算可利用 DesignWare 合成實作，控制與運算邏輯映射到課程提供的 TSMC 0.13 um 標準元件庫，已實例化的 SRAM 則連結至提供的 SRAM macro。合成採用 worst-case library 與指定的 wire-load model 估算時序，最後輸出 gate-level netlist、SDF 與面積／時序報告。

這裡使用的是「該製程提供的 library cells」，不是直接拿抽象的「製程」來接線；而且這一步尚未完成 placement、clock tree synthesis 或 routing。

## 一句話整理

**Synthetic 提供高階運算實作；target 指定技術映射元件庫；link 指定 reference 解析來源；symbol 只負責 schematic 的符號顯示。**