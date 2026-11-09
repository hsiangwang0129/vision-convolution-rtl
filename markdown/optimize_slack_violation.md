# Slack Violation：如何從 Timing Report 找到 RTL 修改位置？

## 原始問題（保留）

起點 mac_term_index_reg[1]
終點則是 mac_result_reg
終點 bit	Slack
1、2、4、3	約 −0.55 ns
0	約 −0.54 ns

你是如何由上面 mac_term_index_reg[1] mac_result_reg 的關係推出 mac_sum <= mac_next_sum;
mac_result <= round_and_clamp(mac_next_sum); 這段最有可能優先修改？？

## 整理後的提問

目前 timing report 中的最差路徑摘要如下：

| 項目 | 內容 |
| --- | --- |
| Startpoint | `mac_term_index_reg[1]` |
| Endpoint | `mac_result_reg` 的各個 bit |
| Endpoint bit 1、2、4、3 的 slack | 約 −0.55 ns |
| Endpoint bit 0 的 slack | 約 −0.54 ns |

如何從這些起點、終點與 slack 資訊，對應到以下 RTL，並判斷這段運算值得優先檢查？

```verilog
mac_sum <= mac_next_sum;
mac_result <= round_and_clamp(mac_next_sum);
```

只看起點與終點就足以做出這個結論嗎？還需要哪些 RTL 與 timing report 證據？

## 解答

### 1. 起點與終點只提供線索，不能單獨決定修改位置

不能只憑 `mac_term_index_reg[1]` 與 `mac_result_reg`，就斷定應該修改上述兩行。

更精確的說法是：**對照 RTL 的資料相依性與 timing report 的中間節點後，這條運算鏈值得優先檢查；但尚未證明它是最佳修改位置。**

負 slack 表示該路徑沒有滿足時序要求，不會直接告訴我們哪一個 RTL 運算最值得修改。

### 2. 從 RTL 追蹤可能的資料路徑

目前 RTL 包含：

```verilog
assign mac_product = multiply_pixel_weight(
	mac_pixel_data, weight_mem[mac_term_index], mac_precision
);
assign mac_next_sum = accumulate_product(mac_sum, mac_product);
```

`mac_term_index` 決定選出哪個 weight，選出的 weight 又參與乘法與累加。因此存在以下組合邏輯相依關係：

```text
mac_term_index 暫存器
	↓ 選擇 weight_mem 中的 weight
乘法（包含 weight 解碼）
	↓
與 mac_sum 相加
	↓
mac_next_sum
	↓ round_and_clamp
mac_result 暫存器
```

雖然起點是 index，而不是像素或 weight 暫存器，但 index 改變時會影響 weight 選擇；選擇邏輯的延遲可能接著串上後續運算延遲。

這是 RTL 層級的候選路徑，不代表合成後一定保留完全相同的運算邊界或 cell 結構。

### 3. 為什麼注意到這兩個 Nonblocking Assignments？

實際 RTL 在收到有效像素時更新累加值，並在最後一項產生結果：

```verilog
mac_sum <= mac_next_sum;
if (mac_term_index == weight_total - 5'd1) begin
	mac_result <= round_and_clamp(mac_next_sum);
```

關鍵不是兩行寫在一起，而是 **`mac_result` 直接使用組合邏輯訊號 `mac_next_sum`，沒有先經過 `mac_sum` 暫存器。**

實際結構是分支：

```text
						   ┌─────────────────→ mac_sum 暫存器
乘法 → 累加 → mac_next_sum ─┤
						   └→ round_and_clamp → mac_result 暫存器
```

不是以下兩個 clock 的運算：

```text
乘法 → 累加 → mac_sum 暫存器 → 下一拍 rounding → mac_result 暫存器
```

`<=` 不會讓下一行等到下一個 clock 才執行。最後一項到來的那個 clock edge，兩個暫存器會擷取各自輸入；通往 `mac_result` 的組合邏輯必須在擷取前及時穩定。

因此，`mac_sum <= mac_next_sum` 本身不是額外增加的組合延遲。值得檢查的是：目前沒有利用 `mac_sum` 暫存器，把累加與 rounding 分到不同 cycle。

### 4. 同一組起點、終點，也可能對應控制路徑

`mac_term_index` 還參與最後一項的判斷：

```verilog
mac_term_index == weight_total - 5'd1
```

因此另一條可能路徑是：

```text
mac_term_index 暫存器
	↓ 最後一項的比較邏輯
結果暫存器的更新選擇邏輯
	↓
mac_result 暫存器
```

這裡的更新選擇可能映射成暫存器前的 mux 或其他等效結構，取決於合成結果。

**必須查看 timing report 中間列出的 cell／pin，才能區分實際走的是資料路徑還是控制路徑。** 若中間經過 weight 選擇、乘法與累加相關邏輯，才支持前面的資料路徑判斷。不能由起終點名稱，直接宣稱整條路徑一定經過全部算術運算。

### 5. 確認路徑後，為什麼考慮簡化 Rounding 或增加一個階段？

確認長運算鏈後，有兩個局部候選方向：

| 方向 | 目的 | 代價與限制 |
| --- | --- | --- |
| 簡化 `round_and_clamp` | 縮短組合運算鏈的尾端，不增加 cycle | DC 可能已做部分簡化，實際效果須重新合成確認 |
| 累加完成後，下一拍才對 `mac_sum` 做 rounding | 用暫存器將累加與 rounding 分開 | 需要新增完成階段、調整握手，且乘法加累加仍可能太慢 |

不能只在原本同一個分支中，將參數改成：

```verilog
mac_result <= round_and_clamp(mac_sum);
```

因為同一個 clock edge 內，右側讀到的是更新前的 `mac_sum`，尚未包含最後一項乘積。要使用完整累加結果，必須明確安排下一個 cycle，並同步處理 `mac_busy`、`mac_result_valid` 與請求控制。

以上是有根據的候選修改方向，不保證一定消除約 −0.55 ns 的違反；修改後仍需驗證功能並重新合成比較 timing report。

## 判斷流程總結

**起終點提供線索 → RTL 找出候選相依路徑 → timing report 中間節點確認實際路徑 → 選擇局部修改 → 功能驗證與重新合成。**

先前「這段最有可能優先修改」的說法省略了中間證據。應改成「這段是值得優先檢查的候選位置」，避免把推測誤當成已確認的最佳解。

