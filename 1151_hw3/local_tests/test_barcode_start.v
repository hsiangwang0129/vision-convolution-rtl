`timescale 1ns/1ps

module barcode_start_tb;
    localparam [10:0] START_C = 11'b11010011100;
    localparam [10:0] K_03 = 11'b10010011000;
    localparam [10:0] K_04 = 11'b10010001100;
    localparam [10:0] K_05 = 11'b10001001100;
    localparam [10:0] K_06 = 11'b10011001000;
    localparam [10:0] W_04 = 11'b10010001100;
    localparam [10:0] W_08 = 11'b10001100100;
    localparam [12:0] STOP_SYMBOL = 13'b1100011101011;
    reg clk, rst_n, in_valid;
    reg [31:0] in_data;
    wire in_ready;
    reg [7:0] image [0:4095];
    reg expected_k_valid;
    reg expected_k_abort;
    reg [10:0] expected_k_symbol;
    reg expected_w_valid;
    reg expected_w_abort;
    reg [10:0] expected_w_symbol;
    reg expected_stop_valid;
    reg expected_stop_abort;
    reg [12:0] expected_stop_symbol;
    reg expected_stop_check_valid;
    reg expected_stop_match;
    integer stop_hit_count, stop_checked_count;
    reg expected_candidate_valid;
    reg [45:0] expected_candidate_bits;
    reg [11:0] expected_candidate_addr;
    reg [45:0] previous_candidate_bits;
    reg [11:0] previous_candidate_addr;
    integer candidate_hit_count;
`ifndef COLLECT_ONLY
    reg expected_k_value_valid;
    reg [7:0] expected_k_value;
    integer decoded_hit_count;
    reg expected_w_value_valid;
    reg [7:0] expected_w_value;
    integer w_decoded_hit_count;
`endif
    integer pixel_idx, word_idx, hit_count, k_hit_count, w_hit_count;

    core u_core (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_in_valid(in_valid), .i_in_data(in_data),
        .o_in_ready(in_ready)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    initial begin
        rst_n = 1'b0;
        in_valid = 1'b0;
        in_data = 32'b0;
        hit_count = 0;
        k_hit_count = 0;
        w_hit_count = 0;
        stop_hit_count = 0;
        stop_checked_count = 0;
        candidate_hit_count = 0;
    `ifndef COLLECT_ONLY
        decoded_hit_count = 0;
        w_decoded_hit_count = 0;
    `endif
        for (pixel_idx = 0; pixel_idx < 4096; pixel_idx = pixel_idx + 1)
            image[pixel_idx] = 8'b0;

        for (pixel_idx = 0; pixel_idx < 11; pixel_idx = pixel_idx + 1) begin
            image[16 + pixel_idx] = {7'b0, START_C[10 - pixel_idx]};
            image[80 + pixel_idx] = {7'b0, START_C[10 - pixel_idx]};
            image[188 + pixel_idx] = {7'b0, START_C[10 - pixel_idx]};
            image[27 + pixel_idx] = {7'b0, K_03[10 - pixel_idx]};
            image[306 + pixel_idx] = {7'b0, START_C[10 - pixel_idx]};
            image[317 + pixel_idx] = {7'b0, K_03[10 - pixel_idx]};
            image[400 + pixel_idx] = {7'b0, START_C[10 - pixel_idx]};
            image[411 + pixel_idx] = {7'b0, K_04[10 - pixel_idx]};
            image[528 + pixel_idx] = {7'b0, START_C[10 - pixel_idx]};
            image[539 + pixel_idx] = {7'b0, K_05[10 - pixel_idx]};
            image[656 + pixel_idx] = {7'b0, START_C[10 - pixel_idx]};
            image[667 + pixel_idx] = {7'b0, K_06[10 - pixel_idx]};
            image[784 + pixel_idx] = {7'b0, START_C[10 - pixel_idx]};
            image[795 + pixel_idx] = {7'b0, K_03[10 - pixel_idx]};
            image[38 + pixel_idx] = {7'b0, W_04[10 - pixel_idx]};
            image[422 + pixel_idx] = {7'b0, W_08[10 - pixel_idx]};
            image[550 + pixel_idx] = {7'b0, K_06[10 - pixel_idx]};
            image[678 + pixel_idx] = {7'b0, W_04[10 - pixel_idx]};
            image[806 + pixel_idx] = {7'b0, W_08[10 - pixel_idx]};
            image[928 + pixel_idx] = {7'b0, START_C[10 - pixel_idx]};
            image[939 + pixel_idx] = {7'b0, K_03[10 - pixel_idx]};
            image[950 + pixel_idx] = {7'b0, W_04[10 - pixel_idx]};
            image[1066 + pixel_idx] = {7'b0, START_C[10 - pixel_idx]};
            image[1077 + pixel_idx] = {7'b0, K_03[10 - pixel_idx]};
            image[1088 + pixel_idx] = {7'b0, W_08[10 - pixel_idx]};
            image[1168 + pixel_idx] = {7'b0, START_C[10 - pixel_idx]};
            image[1179 + pixel_idx] = {7'b0, K_03[10 - pixel_idx]};
            image[1190 + pixel_idx] = {7'b0, W_04[10 - pixel_idx]};
            image[1311 + pixel_idx] = {7'b0, START_C[10 - pixel_idx]};
            image[1322 + pixel_idx] = {7'b0, K_03[10 - pixel_idx]};
            image[1333 + pixel_idx] = {7'b0, W_08[10 - pixel_idx]};
            image[1427 + pixel_idx] = {7'b0, START_C[10 - pixel_idx]};
            image[1438 + pixel_idx] = {7'b0, K_03[10 - pixel_idx]};
            image[1449 + pixel_idx] = {7'b0, W_04[10 - pixel_idx]};
            image[1554 + pixel_idx] = {7'b0, START_C[10 - pixel_idx]};
            image[1565 + pixel_idx] = {7'b0, K_03[10 - pixel_idx]};
            image[1576 + pixel_idx] = {7'b0, W_08[10 - pixel_idx]};
            image[4050 + pixel_idx] = {7'b0, START_C[10 - pixel_idx]};
            image[4061 + pixel_idx] = {7'b0, K_03[10 - pixel_idx]};
            image[4072 + pixel_idx] = {7'b0, W_04[10 - pixel_idx]};
        end
        for (pixel_idx = 0; pixel_idx < 13; pixel_idx = pixel_idx + 1) begin
            image[49 + pixel_idx] = {7'b0, STOP_SYMBOL[12 - pixel_idx]};
            image[336 + pixel_idx] = {7'b0, STOP_SYMBOL[12 - pixel_idx]};
            image[433 + pixel_idx] = {7'b0, STOP_SYMBOL[12 - pixel_idx]};
            image[561 + pixel_idx] = {7'b0, STOP_SYMBOL[12 - pixel_idx]};
            image[689 + pixel_idx] = {7'b0, STOP_SYMBOL[12 - pixel_idx]};
            image[818 + pixel_idx] = {7'b0, STOP_SYMBOL[12 - pixel_idx]};
            image[1201 + pixel_idx] = {7'b0, STOP_SYMBOL[12 - pixel_idx]};
            image[1344 + pixel_idx] = {7'b0, STOP_SYMBOL[12 - pixel_idx]};
            image[1460 + pixel_idx] = {7'b0, STOP_SYMBOL[12 - pixel_idx]};
            image[1587 + pixel_idx] = {7'b0, STOP_SYMBOL[12 - pixel_idx]};
            image[4083 + pixel_idx] = {7'b0, STOP_SYMBOL[12 - pixel_idx]};
        end
        image[84][0] = ~image[84][0];
        image[445][0] = ~image[445][0];

        #12 rst_n = 1'b1;
        for (word_idx = 0; word_idx < 1024; word_idx = word_idx + 1) begin
            @(negedge clk);
            in_valid = 1'b1;
            in_data = {image[word_idx * 4], image[word_idx * 4 + 1],
                       image[word_idx * 4 + 2], image[word_idx * 4 + 3]};
            @(posedge clk);
            while (in_ready !== 1'b1) @(posedge clk);
        end
        @(negedge clk);
        in_valid = 1'b0;
        wait (u_core.read_finished === 1'b1);
        repeat (4) @(posedge clk);
        #3;
        if (hit_count != 13)
            $fatal(1, "Expected thirteen Start C hits, got %0d", hit_count);
        if (k_hit_count != 12)
            $fatal(1, "Expected twelve K symbols, got %0d", k_hit_count);
        if (w_hit_count != 10)
            $fatal(1, "Expected ten W symbols, got %0d", w_hit_count);
        if (stop_hit_count != 8 || stop_checked_count != 8)
            $fatal(1, "Expected eight Stop symbols/checks, got %0d/%0d",
                   stop_hit_count, stop_checked_count);
        if (candidate_hit_count != 6)
            $fatal(1, "Expected six complete row candidates, got %0d", candidate_hit_count);
`ifndef COLLECT_ONLY
        if (decoded_hit_count != 12)
            $fatal(1, "Expected twelve decoded K values, got %0d", decoded_hit_count);
        if (w_decoded_hit_count != 10)
            $fatal(1, "Expected ten decoded W values, got %0d", w_decoded_hit_count);
        $display("PASS: K values 3, 4, 5, 0 and recovery decoded with single-cycle valid");
        $display("PASS: W values 4, 8, 0 and recovery decoded with single-cycle valid");
`endif
        $display("PASS: Start C detected; wrong-bit and cross-row rejected");
        $display("PASS: K symbols collected correctly, including invalid 06");
        $display("PASS: cross-row K rejected; collection recovered at pixels 411 through 421");
        $display("PASS: W follows K without losing its first bit, including invalid K");
        $display("PASS: cross-row W and next-row W start rejected; collection recovered");
        $display("PASS: W ending at column 63 accepted");
        $display("PASS: Stop collected and checked; wrong-bit and shifted patterns rejected");
        $display("PASS: cross-row and orphan Stop rejected; subsequent candidates recovered");
        $display("PASS: Stop ending at column 63 and final pixel 4095 accepted");
        $display("PASS: six row candidates preserve all 46 bits and aligned start addresses");
        $display("PASS: invalid K/W remain candidates; incomplete and wrong Stop rejected");
        $display("PASS: candidate valid timing, held data, column 63 and final pixel checked");
        $finish;
    end

    always @(negedge clk) begin
        if (rst_n && u_core.start_valid === 1'b1) begin
            case (hit_count)
                0: if (u_core.start_addr !== 12'd16)
                    $fatal(1, "Expected Start C at 16, got %0d", u_core.start_addr);
                1: if (u_core.start_addr !== 12'd306)
                    $fatal(1, "Expected Start C at 306, got %0d", u_core.start_addr);
                2: if (u_core.start_addr !== 12'd400)
                    $fatal(1, "Expected Start C at 400, got %0d", u_core.start_addr);
                3: if (u_core.start_addr !== 12'd528)
                    $fatal(1, "Expected Start C at 528, got %0d", u_core.start_addr);
                4: if (u_core.start_addr !== 12'd656)
                    $fatal(1, "Expected Start C at 656, got %0d", u_core.start_addr);
                5: if (u_core.start_addr !== 12'd784)
                    $fatal(1, "Expected Start C at 784, got %0d", u_core.start_addr);
                6: if (u_core.start_addr !== 12'd928)
                    $fatal(1, "Expected Start C at 928, got %0d", u_core.start_addr);
                7: if (u_core.start_addr !== 12'd1066)
                    $fatal(1, "Expected Start C at 1066, got %0d", u_core.start_addr);
                8: if (u_core.start_addr !== 12'd1168)
                    $fatal(1, "Expected Start C at 1168, got %0d", u_core.start_addr);
                9: if (u_core.start_addr !== 12'd1311)
                    $fatal(1, "Expected Start C at 1311, got %0d", u_core.start_addr);
                10: if (u_core.start_addr !== 12'd1427)
                    $fatal(1, "Expected Start C at 1427, got %0d", u_core.start_addr);
                11: if (u_core.start_addr !== 12'd1554)
                    $fatal(1, "Expected Start C at 1554, got %0d", u_core.start_addr);
                12: if (u_core.start_addr !== 12'd4050)
                    $fatal(1, "Expected Start C at 4050, got %0d", u_core.start_addr);
                default: $fatal(1, "Unexpected extra Start C at %0d", u_core.start_addr);
            endcase
            hit_count = hit_count + 1;
        end
    end

    always @(posedge clk) begin
        case (u_core.pixel_addr)
            12'd37, 12'd805, 12'd949, 12'd1087,
            12'd1189, 12'd1332, 12'd1448, 12'd1575,
            12'd4071: expected_k_symbol = K_03;
            12'd421: expected_k_symbol = K_04;
            12'd549: expected_k_symbol = K_05;
            12'd677: expected_k_symbol = K_06;
            default: expected_k_symbol = 11'b0;
        endcase
        expected_k_valid = rst_n && (u_core.pixel_valid === 1'b1) &&
                           ((u_core.pixel_addr === 12'd37) ||
                            (u_core.pixel_addr === 12'd421) ||
                            (u_core.pixel_addr === 12'd549) ||
                            (u_core.pixel_addr === 12'd677) ||
                            (u_core.pixel_addr === 12'd805) ||
                            (u_core.pixel_addr === 12'd949) ||
                            (u_core.pixel_addr === 12'd1087) ||
                            (u_core.pixel_addr === 12'd1189) ||
                            (u_core.pixel_addr === 12'd1332) ||
                            (u_core.pixel_addr === 12'd1448) ||
                            (u_core.pixel_addr === 12'd1575) ||
                            (u_core.pixel_addr === 12'd4071));
        expected_k_abort = rst_n && (u_core.pixel_valid === 1'b1) &&
                           (u_core.pixel_addr === 12'd320);
        #2;
        if (!rst_n) begin
            if ({u_core.k_symbol_valid, u_core.k_symbol,
                 u_core.k_count, u_core.k_collecting} !== 17'b0)
                $fatal(1, "K symbol and collection state must be zero during reset");
        end else begin
            if (expected_k_abort &&
                ({u_core.k_collecting, u_core.k_count} !== 5'b0))
                $fatal(1, "K collection must abort at row boundary 320: collecting=%b, count=%0d",
                       u_core.k_collecting, u_core.k_count);
            if (u_core.k_symbol_valid !== expected_k_valid)
                $fatal(1, "K valid mismatch: expected %b, got %b",
                       expected_k_valid, u_core.k_symbol_valid);
            if (expected_k_valid) begin
                if (u_core.k_symbol !== expected_k_symbol)
                    $fatal(1, "Expected K bits %b, got %b",
                           expected_k_symbol, u_core.k_symbol);
                k_hit_count = k_hit_count + 1;
            end
        end
    end

    always @(posedge clk) begin
        case (u_core.pixel_addr)
            12'd48, 12'd688, 12'd1200, 12'd1459,
            12'd4082: expected_w_symbol = W_04;
            12'd432, 12'd816, 12'd1343, 12'd1586: expected_w_symbol = W_08;
            12'd560: expected_w_symbol = K_06;
            default: expected_w_symbol = 11'b0;
        endcase
        expected_w_valid = rst_n && (u_core.pixel_valid === 1'b1) &&
                           ((u_core.pixel_addr === 12'd48) ||
                            (u_core.pixel_addr === 12'd432) ||
                            (u_core.pixel_addr === 12'd560) ||
                            (u_core.pixel_addr === 12'd688) ||
                            (u_core.pixel_addr === 12'd816) ||
                            (u_core.pixel_addr === 12'd1200) ||
                            (u_core.pixel_addr === 12'd1343) ||
                            (u_core.pixel_addr === 12'd1459) ||
                            (u_core.pixel_addr === 12'd1586) ||
                            (u_core.pixel_addr === 12'd4082));
        expected_w_abort = rst_n && (u_core.pixel_valid === 1'b1) &&
                           ((u_core.pixel_addr === 12'd960) ||
                            (u_core.pixel_addr === 12'd1088));
        #2;
        if (!rst_n) begin
            if ({u_core.w_symbol_valid, u_core.w_symbol,
                 u_core.w_count, u_core.w_collecting} !== 17'b0)
                $fatal(1, "W symbol and collection state must be zero during reset");
        end else begin
            if (expected_w_abort &&
                ({u_core.w_collecting, u_core.w_count} !== 5'b0))
                $fatal(1, "W collection must abort at row boundary");
            if (u_core.w_symbol_valid !== expected_w_valid)
                $fatal(1, "W valid mismatch: expected %b, got %b",
                       expected_w_valid, u_core.w_symbol_valid);
            if (expected_w_valid) begin
                if (u_core.w_symbol !== expected_w_symbol)
                    $fatal(1, "Expected W bits %b, got %b",
                           expected_w_symbol, u_core.w_symbol);
                w_hit_count = w_hit_count + 1;
            end
        end
    end

    always @(posedge clk) begin
        case (u_core.pixel_addr)
            12'd61, 12'd573, 12'd701, 12'd1213,
            12'd1599, 12'd4095: expected_stop_symbol = STOP_SYMBOL;
            12'd445: expected_stop_symbol = STOP_SYMBOL ^ 13'd1;
            12'd829: expected_stop_symbol = {1'b0, STOP_SYMBOL[12:1]};
            default: expected_stop_symbol = 13'b0;
        endcase
        expected_stop_valid = rst_n && (u_core.pixel_valid === 1'b1) &&
                              ((u_core.pixel_addr === 12'd61) ||
                               (u_core.pixel_addr === 12'd445) ||
                               (u_core.pixel_addr === 12'd573) ||
                               (u_core.pixel_addr === 12'd701) ||
                               (u_core.pixel_addr === 12'd829) ||
                               (u_core.pixel_addr === 12'd1213) ||
                               (u_core.pixel_addr === 12'd1599) ||
                               (u_core.pixel_addr === 12'd4095));
        expected_stop_abort = rst_n && (u_core.pixel_valid === 1'b1) &&
                              ((u_core.pixel_addr === 12'd1344) ||
                               (u_core.pixel_addr === 12'd1472));
        #2;
        if (!rst_n) begin
            if ({u_core.stop_symbol_valid, u_core.stop_symbol,
                 u_core.stop_count, u_core.stop_collecting} !== 19'b0)
                $fatal(1, "Stop symbol and collection state must be zero during reset");
        end else begin
            if (expected_stop_abort &&
                ({u_core.stop_collecting, u_core.stop_count} !== 5'b0))
                $fatal(1, "Stop collection must abort at row boundary");
            if (u_core.stop_symbol_valid !== expected_stop_valid)
                $fatal(1, "Stop valid mismatch: expected %b, got %b",
                       expected_stop_valid, u_core.stop_symbol_valid);
            if (expected_stop_valid) begin
                if (u_core.stop_symbol !== expected_stop_symbol)
                    $fatal(1, "Expected Stop bits %b, got %b",
                           expected_stop_symbol, u_core.stop_symbol);
                stop_hit_count = stop_hit_count + 1;
            end
        end
    end

    always @(posedge clk) begin
        expected_stop_check_valid = rst_n && (u_core.stop_symbol_valid === 1'b1);
        expected_stop_match = (stop_checked_count != 1) && (stop_checked_count != 4);
        #2;
        if (!rst_n) begin
            if ({u_core.stop_check_valid, u_core.stop_match} !== 2'b0)
                $fatal(1, "Stop check outputs must be zero during reset");
        end else begin
            if (u_core.stop_check_valid !== expected_stop_check_valid)
                $fatal(1, "Stop check valid mismatch: expected %b, got %b",
                       expected_stop_check_valid, u_core.stop_check_valid);
            if (expected_stop_check_valid) begin
                if (stop_checked_count >= 8)
                    $fatal(1, "Unexpected extra Stop check");
                if (u_core.stop_match !== expected_stop_match)
                    $fatal(1, "Stop check #%0d: expected match=%b, got %b",
                           stop_checked_count, expected_stop_match, u_core.stop_match);
                stop_checked_count = stop_checked_count + 1;
            end
        end
    end

    always @(posedge clk) begin
        expected_candidate_valid = 1'b0;
        expected_candidate_addr = 12'd0;
        expected_candidate_bits = 46'd0;
        previous_candidate_bits = u_core.candidate_bits;
        previous_candidate_addr = u_core.candidate_addr;
        if (rst_n && u_core.pixel_valid === 1'b1) begin
            case (u_core.pixel_addr)
                12'd61: begin
                    expected_candidate_valid = 1'b1;
                    expected_candidate_addr = 12'd16;
                    expected_candidate_bits = {START_C, K_03, W_04, STOP_SYMBOL};
                end
                12'd573: begin
                    expected_candidate_valid = 1'b1;
                    expected_candidate_addr = 12'd528;
                    expected_candidate_bits = {START_C, K_05, K_06, STOP_SYMBOL};
                end
                12'd701: begin
                    expected_candidate_valid = 1'b1;
                    expected_candidate_addr = 12'd656;
                    expected_candidate_bits = {START_C, K_06, W_04, STOP_SYMBOL};
                end
                12'd1213: begin
                    expected_candidate_valid = 1'b1;
                    expected_candidate_addr = 12'd1168;
                    expected_candidate_bits = {START_C, K_03, W_04, STOP_SYMBOL};
                end
                12'd1599: begin
                    expected_candidate_valid = 1'b1;
                    expected_candidate_addr = 12'd1554;
                    expected_candidate_bits = {START_C, K_03, W_08, STOP_SYMBOL};
                end
                12'd4095: begin
                    expected_candidate_valid = 1'b1;
                    expected_candidate_addr = 12'd4050;
                    expected_candidate_bits = {START_C, K_03, W_04, STOP_SYMBOL};
                end
            endcase
        end
        #2;
        if (!rst_n) begin
            if ({u_core.candidate_valid, u_core.candidate_bits,
                 u_core.candidate_addr, u_core.barcode_window} !== 105'd0)
                $fatal(1, "Candidate data, address, valid and window must reset to zero");
        end else begin
            if (u_core.candidate_valid !== expected_candidate_valid)
                $fatal(1, "Candidate valid mismatch: expected %b, got %b",
                       expected_candidate_valid, u_core.candidate_valid);
            if (expected_candidate_valid) begin
                if (u_core.candidate_bits !== expected_candidate_bits ||
                    u_core.candidate_addr !== expected_candidate_addr)
                    $fatal(1, "Candidate mismatch: expected addr=%0d bits=%b, got addr=%0d bits=%b",
                           expected_candidate_addr, expected_candidate_bits,
                           u_core.candidate_addr, u_core.candidate_bits);
                candidate_hit_count = candidate_hit_count + 1;
            end else if (u_core.candidate_bits !== previous_candidate_bits ||
                         u_core.candidate_addr !== previous_candidate_addr)
                $fatal(1, "Candidate data/address changed without a new candidate");
        end
    end

`ifndef COLLECT_ONLY
    always @(posedge clk) begin
        expected_k_value_valid = rst_n && (u_core.k_symbol_valid === 1'b1);
        case (decoded_hit_count)
            0, 4, 5, 6, 7, 8, 9, 10, 11: expected_k_value = 8'd3;
            1: expected_k_value = 8'd4;
            2: expected_k_value = 8'd5;
            3: expected_k_value = 8'd0;
            default: expected_k_value = 8'bx;
        endcase
        #2;
        if (!rst_n) begin
            if ({u_core.k_value_valid, u_core.k_value} !== 9'b0)
                $fatal(1, "K decoded outputs must be zero during reset");
        end else begin
            if (u_core.k_value_valid !== expected_k_value_valid)
                $fatal(1, "Decoded K valid mismatch: expected %b, got %b",
                       expected_k_value_valid, u_core.k_value_valid);
            if (expected_k_value_valid) begin
                if (decoded_hit_count >= 12)
                    $fatal(1, "Unexpected extra decoded K value");
                if (u_core.k_value !== expected_k_value)
                    $fatal(1, "Decoded K #%0d: expected %0d, got %0d",
                           decoded_hit_count, expected_k_value, u_core.k_value);
                decoded_hit_count = decoded_hit_count + 1;
            end
        end
    end

    always @(posedge clk) begin
        expected_w_value_valid = rst_n && (u_core.w_symbol_valid === 1'b1);
        case (w_decoded_hit_count)
            0, 3, 5, 7, 9: expected_w_value = 8'd4;
            1, 4, 6, 8: expected_w_value = 8'd8;
            2: expected_w_value = 8'd0;
            default: expected_w_value = 8'bx;
        endcase
        #2;
        if (!rst_n) begin
            if ({u_core.w_value_valid, u_core.w_value} !== 9'b0)
                $fatal(1, "W decoded outputs must be zero during reset");
        end else begin
            if (u_core.w_value_valid !== expected_w_value_valid)
                $fatal(1, "Decoded W valid mismatch: expected %b, got %b",
                       expected_w_value_valid, u_core.w_value_valid);
            if (expected_w_value_valid) begin
                if (w_decoded_hit_count >= 10)
                    $fatal(1, "Unexpected extra decoded W value");
                if (u_core.w_value !== expected_w_value)
                    $fatal(1, "Decoded W #%0d: expected %0d, got %0d",
                           w_decoded_hit_count, expected_w_value, u_core.w_value);
                w_decoded_hit_count = w_decoded_hit_count + 1;
            end
        end
    end
`endif

    initial begin
        #100000;
        $fatal(1, "Barcode test timed out");
    end
endmodule

module barcode_height_tb #(parameter WEIGHT_ONLY = 0, parameter DECODE_ONLY = 0,
                          parameter CONTROL_ONLY = 0);
    localparam [10:0] START_C = 11'b11010011100;
    localparam [10:0] K_03 = 11'b10010011000;
    localparam [10:0] K_06 = 11'b10011001000;
    localparam [10:0] W_04 = 11'b10010001100;
    localparam [10:0] W_08 = 11'b10001100100;
    localparam [12:0] STOP_SYMBOL = 13'b1100011101011;
    localparam [45:0] MODE_34 = {START_C, K_03, W_04, STOP_SYMBOL};
    localparam [45:0] MODE_38 = {START_C, K_03, W_08, STOP_SYMBOL};
    localparam [45:0] MODE_44 = {START_C, 11'b10010001100, W_04, STOP_SYMBOL};
    localparam [45:0] MODE_48 = {START_C, 11'b10010001100, W_08, STOP_SYMBOL};
    localparam [45:0] MODE_54 = {START_C, 11'b10001001100, W_04, STOP_SYMBOL};
    localparam [45:0] MODE_58 = {START_C, 11'b10001001100, W_08, STOP_SYMBOL};
    localparam [45:0] INVALID_K = {START_C, K_06, W_04, STOP_SYMBOL};
    localparam [45:0] INVALID_W = {START_C, K_03, K_06, STOP_SYMBOL};
    reg clk, rst_n, in_valid;
    reg [31:0] in_data;
    wire in_ready;
    reg [7:0] image [0:4095];
    reg case_active, expect_match, expected_verified;
    reg [45:0] expected_bits, held_bits, overlapping_bits;
    reg [11:0] expected_addr, held_addr;
    integer case_number, verified_count, pixel_index, row_index, bit_index;
    reg expected_configuration;
    reg [15:0] expected_config_data, held_config_data;
    integer configuration_count;
    reg [7:0] original_weights [0:24];
    integer expected_weight_total, expected_weight_precision;

    core u_core (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_in_valid(in_valid), .i_in_data(in_data), .o_in_ready(in_ready)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task clear_image;
        begin
            for (pixel_index = 0; pixel_index < 4096; pixel_index = pixel_index + 1)
                image[pixel_index] = 8'd0;
        end
    endtask

    task put_row;
        input integer row_number;
        input integer column_number;
        input [45:0] bits;
        integer offset;
        begin
            for (offset = 0; offset < 46; offset = offset + 1)
                image[row_number * 64 + column_number + offset] = {7'd0, bits[45 - offset]};
        end
    endtask

    task run_case;
        input integer number;
        input should_match;
        input [11:0] top_addr;
        input [45:0] bits;
        integer word_index;
        begin
            case_number = number;
            expect_match = should_match;
            expected_addr = top_addr;
            expected_bits = bits;
            verified_count = 0;
            configuration_count = 0;
            case (bits)
                MODE_34: expected_config_data = 16'h0304;
                MODE_38: expected_config_data = 16'h0308;
                MODE_44: expected_config_data = 16'h0404;
                MODE_48: expected_config_data = 16'h0408;
                MODE_54: expected_config_data = 16'h0504;
                MODE_58: expected_config_data = 16'h0508;
                default: expected_config_data = 16'd0;
            endcase
            if (!should_match) expected_config_data = 16'd0;
            @(negedge clk);
            rst_n = 1'b0;
            in_valid = 1'b0;
            repeat (2) @(negedge clk);
            rst_n = 1'b1;
            case_active = 1'b1;
            for (word_index = 0; word_index < 1024; word_index = word_index + 1) begin
                @(negedge clk);
                in_valid = 1'b1;
                in_data = {image[word_index * 4], image[word_index * 4 + 1],
                           image[word_index * 4 + 2], image[word_index * 4 + 3]};
                @(posedge clk);
                while (in_ready !== 1'b1) @(posedge clk);
            end
            @(negedge clk);
            in_valid = 1'b0;
            wait (u_core.read_finished === 1'b1);
            repeat (6) @(posedge clk);
            #3;
            if (verified_count != (should_match ? 1 : 0))
                $fatal(1, "Height case %0d: expected %0d result, got %0d",
                       number, should_match ? 1 : 0, verified_count);
            if (configuration_count != 1)
                $fatal(1, "Config case %0d: expected one output, got %0d",
                       number, configuration_count);
            case_active = 1'b0;
            $display("PASS: height/config case %0d, verified=%0d, K/W=%04h",
                     number, verified_count, expected_config_data);
        end
    endtask

    task check_weight_decode;
        integer raw_value;
        integer precision;
        integer expected_integer;
        integer decoded_integer;
        begin
            for (precision = 4; precision <= 8; precision = precision + 4) begin
                for (raw_value = 0; raw_value < 256; raw_value = raw_value + 1) begin
                    if (precision == 4) begin
                        expected_integer = raw_value / 16;
                        if (expected_integer >= 8) expected_integer = expected_integer - 16;
                        expected_integer = expected_integer * 16;
                    end else begin
                        expected_integer = raw_value;
                        if (expected_integer >= 128) expected_integer = expected_integer - 256;
                    end
                    decoded_integer = u_core.decode_weight(raw_value[7:0], precision[7:0]);
                    if (decoded_integer !== expected_integer)
                        $fatal(1, "W%0d byte=%02h: expected Q0.7 integer=%0d, got %0d",
                               precision, raw_value[7:0], expected_integer, decoded_integer);
                end
                $display("PASS: W%0d signed decode, all 256 byte patterns", precision);
            end
            if (u_core.decode_weight(8'hff, 8'd0) !== 8'sd0)
                $fatal(1, "Unsupported precision must decode to zero");
        end
    endtask

    task check_weights;
        input integer expected_count;
        integer weight_index;
        integer expected_integer;
        integer decoded_integer;
        reg [7:0] expected_byte;
        begin
            if (u_core.weight_count !== expected_count ||
                u_core.weight_total !== expected_weight_total ||
                u_core.weights_loaded !== (expected_count == expected_weight_total) ||
                in_ready !== (expected_count < expected_weight_total))
                $fatal(1, "Weight state mismatch: expected count=%0d, got count=%0d ready=%b loaded=%b",
                       expected_count, u_core.weight_count, in_ready, u_core.weights_loaded);
            for (weight_index = 0; weight_index < 25; weight_index = weight_index + 1) begin
                expected_byte = weight_index < expected_count ?
                                17 * (weight_index + 1) : original_weights[weight_index];
                if (weight_index < expected_count && expected_weight_precision == 4)
                    expected_byte = expected_byte & 8'hf0;
                if (u_core.weight_mem[weight_index] !== expected_byte)
                    $fatal(1, "Weight[%0d]: expected %02h, got %02h",
                           weight_index, expected_byte, u_core.weight_mem[weight_index]);
                if (weight_index < expected_count) begin
                    expected_integer = expected_byte;
                    if (expected_integer >= 128) expected_integer = expected_integer - 256;
                    decoded_integer = u_core.decode_weight(u_core.weight_mem[weight_index],
                                                           u_core.o_out_data2);
                    if (decoded_integer !== expected_integer)
                        $fatal(1, "Received weight[%0d]: signed decode expected %0d, got %0d",
                               weight_index, expected_integer, decoded_integer);
                end
            end
            if (u_core.sram_wen !== 1'b1 || u_core.o_exe_finish !== 1'b0 ||
                {u_core.o_out_valid4, u_core.o_out_valid3,
                 u_core.o_out_valid2, u_core.o_out_valid1} !== 4'b0000)
                $fatal(1, "Weight reception must not write image SRAM, emit outputs or finish");
        end
    endtask

    task send_weight;
        input [31:0] data;
        input integer expected_count;
        begin
            @(negedge clk);
            in_valid = 1'b1;
            in_data = expected_weight_precision == 4 ? data & 32'hf0f0f0f0 : data;
            @(posedge clk);
            while (in_ready !== 1'b1) @(posedge clk);
            #3;
            check_weights(expected_count);
            $display("PASS: accepted weight word %08h, count=%0d", in_data, expected_count);
        end
    endtask

    task run_weight_case;
        input integer kernel_size;
        input integer precision;
        integer weight_index;
        integer address_index;
        begin
            expected_weight_total = kernel_size * kernel_size;
            expected_weight_precision = precision;
            for (weight_index = 0; weight_index < 25; weight_index = weight_index + 1)
                original_weights[weight_index] = u_core.weight_mem[weight_index];
            check_weights(0);
            send_weight(32'h11223344, 4);
            @(negedge clk);
            in_valid = 1'b0;
            in_data = 32'hdeadbeef;
            repeat (5) begin
                @(posedge clk);
                #3;
                check_weights(4);
            end
            send_weight(32'h55667788, 8);
            if (kernel_size == 3) begin
                send_weight(32'h99aabbcc, 9);
            end else begin
                send_weight(32'h99aabbcc, 12);
                send_weight(32'hddeeff10, 16);
                if (kernel_size == 5) begin
                    send_weight(32'h21324354, 20);
                    send_weight(32'h65768798, 24);
                    send_weight(32'ha9aabbcc, 25);
                end
            end
            @(negedge clk);
            in_data = 32'hdeadbeef;
            repeat (4) begin
                @(posedge clk);
                #3;
                check_weights(expected_weight_total);
            end
            @(negedge clk);
            in_valid = 1'b0;
            for (address_index = 0; address_index < 4096; address_index = address_index + 1)
                if (u_core.u_image_sram.mem[address_index] !== image[address_index])
                    $fatal(1, "Weight input corrupted image SRAM at address %0d", address_index);
            rst_n = 1'b0;
            #2;
            if ({u_core.weight_count, u_core.weights_loaded, in_ready} !== 7'd0)
                $fatal(1, "Weight count, loaded and ready must reset asynchronously");
            $display("PASS: K=%0d W=%0d, %0d raw/signed weights, valid gaps, ignored tail/extra data, intact image, reset",
                     kernel_size, precision, expected_weight_total);
        end
    endtask

    task check_interrupted_reset;
        integer weight_index;
        begin
            if (u_core.weight_count !== 5'd0 || u_core.weights_loaded !== 1'b0 ||
                in_ready !== 1'b0 || u_core.config_sent !== 1'b0 ||
                u_core.height_found !== 1'b0 || u_core.image_loaded !== 1'b0 ||
                u_core.sram_wen !== 1'b1)
                $fatal(1, "Interrupted weight reception did not reset control state");
            for (weight_index = 0; weight_index < 25; weight_index = weight_index + 1)
                if (u_core.weight_mem[weight_index] !== original_weights[weight_index])
                    $fatal(1, "Weight[%0d] changed during reset", weight_index);
        end
    endtask

    task interrupt_weight_reception;
        integer weight_index;
        begin
            expected_weight_total = 25;
            expected_weight_precision = 8;
            for (weight_index = 0; weight_index < 25; weight_index = weight_index + 1)
                original_weights[weight_index] = u_core.weight_mem[weight_index];
            check_weights(0);
            send_weight(32'h11223344, 4);
            send_weight(32'h55667788, 8);
            send_weight(32'h99aabbcc, 12);
            send_weight(32'hddeeff10, 16);
            send_weight(32'h21324354, 20);
            send_weight(32'h65768798, 24);
            for (weight_index = 0; weight_index < 25; weight_index = weight_index + 1)
                original_weights[weight_index] = u_core.weight_mem[weight_index];
            in_data = 32'hdeadbeef;
            #1;
            rst_n = 1'b0;
            #0.5;
            check_interrupted_reset;
            repeat (2) begin
                @(posedge clk);
                #2;
                check_interrupted_reset;
            end
            @(negedge clk);
            in_valid = 1'b0;
            $display("PASS: async reset after 24/25 weights, pending valid blocked, stored bytes retained");
        end
    endtask

    task check_invalid_rejection;
        integer weight_index;
        integer address_index;
        integer cycle_index;
        begin
            for (weight_index = 0; weight_index < 25; weight_index = weight_index + 1)
                original_weights[weight_index] = u_core.weight_mem[weight_index];
            @(negedge clk);
            in_valid = 1'b1;
            for (cycle_index = 0; cycle_index < 8; cycle_index = cycle_index + 1) begin
                in_data = 32'hdeadbeef + cycle_index;
                @(posedge clk);
                #3;
                if (in_ready !== 1'b0 || u_core.weight_count !== 5'd0 ||
                    u_core.weights_loaded !== 1'b0 || u_core.height_found !== 1'b0 ||
                    u_core.config_sent !== 1'b1 || u_core.o_exe_finish !== 1'b1 ||
                    u_core.sram_wen !== 1'b1)
                    $fatal(1, "Invalid case %0d accepted input or changed completion state", case_number);
                if ({u_core.o_out_valid4, u_core.o_out_valid3,
                     u_core.o_out_valid2, u_core.o_out_valid1} !== 4'b0000 ||
                    {u_core.o_out_data1, u_core.o_out_data2, u_core.o_out_data3,
                     u_core.o_out_data4, u_core.o_out_addr1, u_core.o_out_addr2,
                     u_core.o_out_addr3, u_core.o_out_addr4} !== 80'd0)
                    $fatal(1, "Invalid case %0d emitted extra outputs or changed zero configuration", case_number);
                for (weight_index = 0; weight_index < 25; weight_index = weight_index + 1)
                    if (u_core.weight_mem[weight_index] !== original_weights[weight_index])
                        $fatal(1, "Invalid case %0d modified weight[%0d]", case_number, weight_index);
                @(negedge clk);
            end
            in_valid = 1'b0;
            for (address_index = 0; address_index < 4096; address_index = address_index + 1)
                if (u_core.u_image_sram.mem[address_index] !== image[address_index])
                    $fatal(1, "Invalid case %0d modified image SRAM", case_number);
            $display("PASS: invalid case %0d, ready=0, no weight/image writes or extra outputs, finish held",
                     case_number);
        end
    endtask

    always @(posedge clk) begin
        expected_verified = case_active && rst_n && expect_match &&
                            (u_core.candidate_valid === 1'b1) &&
                            (u_core.candidate_addr == expected_addr + 12'd576);
        held_bits = u_core.verified_bits;
        held_addr = u_core.verified_addr;
        expected_configuration = case_active && rst_n && configuration_count == 0 &&
            (expect_match ? (u_core.barcode_verified === 1'b1) :
             ((u_core.read_finished === 1'b1) && (u_core.read_pending === 1'b0) &&
              (u_core.pixel_valid === 1'b0) && (u_core.candidate_valid === 1'b0)));
        held_config_data = {u_core.o_out_data1, u_core.o_out_data2};
        #2;
        if (!rst_n) begin
            if ({u_core.barcode_verified, u_core.verified_bits,
                 u_core.verified_addr} !== 59'd0)
                $fatal(1, "Height outputs must reset to zero");
                if ({u_core.o_out_data1, u_core.o_out_data2, u_core.o_out_data3,
                 u_core.o_out_data4, u_core.o_out_addr1, u_core.o_out_addr2,
                 u_core.o_out_addr3, u_core.o_out_addr4, u_core.o_out_valid1,
                 u_core.o_out_valid2, u_core.o_out_valid3, u_core.o_out_valid4,
                 u_core.o_exe_finish} !== 85'd0)
                $fatal(1, "External outputs must reset to zero");
        end else if (case_active) begin
            if (u_core.barcode_verified !== expected_verified)
                $fatal(1, "Height case %0d: expected verified=%b, got %b",
                       case_number, expected_verified, u_core.barcode_verified);
            if (expected_verified) begin
                if (u_core.verified_bits !== expected_bits ||
                    u_core.verified_addr !== expected_addr)
                    $fatal(1, "Height case %0d: full bits or top-left address mismatch", case_number);
                verified_count = verified_count + 1;
            end else if (u_core.verified_bits !== held_bits || u_core.verified_addr !== held_addr)
                $fatal(1, "Height result changed without verification");
            if ({u_core.o_out_valid4, u_core.o_out_valid3,
                 u_core.o_out_valid2, u_core.o_out_valid1} !==
                (expected_configuration ? 4'b0011 : 4'b0000))
                $fatal(1, "Config case %0d: valid pattern or pulse timing mismatch", case_number);
            if (expected_configuration) begin
                if ({u_core.o_out_data1, u_core.o_out_data2} !== expected_config_data)
                    $fatal(1, "Config case %0d: K/W mismatch", case_number);
                configuration_count = configuration_count + 1;
            end else if ({u_core.o_out_data1, u_core.o_out_data2} !== held_config_data)
                $fatal(1, "Configuration data changed without valid");
            if ({u_core.o_out_data3, u_core.o_out_data4} !== 16'd0 ||
                {u_core.o_out_addr1, u_core.o_out_addr2,
                 u_core.o_out_addr3, u_core.o_out_addr4} !== 48'd0)
                $fatal(1, "Unused configuration data and addresses must stay zero");
            if (u_core.o_exe_finish !== (!expect_match && configuration_count != 0))
                $fatal(1, "Config case %0d: finish missing or asserted too early", case_number);
            if (in_valid && (u_core.o_out_valid1 || u_core.o_out_valid2))
                $fatal(1, "Input and configuration valid must not overlap");
        end
    end

    initial begin
        rst_n = 1'b0;
        in_valid = 1'b0;
        in_data = 32'd0;
        case_active = 1'b0;
        expect_match = 1'b0;
        expected_addr = 12'd0;
        expected_bits = 46'd0;
        case_number = 0;
        verified_count = 0;
        configuration_count = 0;
        expected_config_data = 16'd0;

        if (DECODE_ONLY) begin
            check_weight_decode;
            $finish;
        end

        if (CONTROL_ONLY) begin
            clear_image;
            for (row_index = 2; row_index < 12; row_index = row_index + 1)
                put_row(row_index, 0, MODE_58);
            run_case(29, 1'b1, 12'd128, MODE_58);
            interrupt_weight_reception;

            clear_image;
            for (row_index = 4; row_index < 14; row_index = row_index + 1)
                put_row(row_index, 18, MODE_34);
            run_case(30, 1'b1, 12'd274, MODE_34);
            run_weight_case(3, 4);
            $display("PASS: fresh image/config and nine new W4 weights after interrupted W8 frame");

            clear_image;
            for (row_index = 2; row_index < 12; row_index = row_index + 1)
                put_row(row_index, 0, INVALID_K);
            run_case(31, 1'b0, 12'd128, INVALID_K);
            check_invalid_rejection;

            clear_image;
            for (row_index = 2; row_index < 12; row_index = row_index + 1)
                put_row(row_index, 0, INVALID_W);
            run_case(32, 1'b0, 12'd128, INVALID_W);
            check_invalid_rejection;

            clear_image;
            run_case(33, 1'b0, 12'd0, 46'd0);
            check_invalid_rejection;
            $display("PASS: interrupted weight reset/recovery and all invalid rejection cases");
            $finish;
        end

        if (WEIGHT_ONLY) begin
            clear_image;
            for (row_index = 2; row_index < 12; row_index = row_index + 1)
                put_row(row_index, 0, MODE_38);
            run_case(23, 1'b1, 12'd128, MODE_38);
            run_weight_case(3, 8);

            clear_image;
            for (row_index = 2; row_index < 12; row_index = row_index + 1)
                put_row(row_index, 0, MODE_48);
            run_case(24, 1'b1, 12'd128, MODE_48);
            run_weight_case(4, 8);

            clear_image;
            for (row_index = 2; row_index < 12; row_index = row_index + 1)
                put_row(row_index, 0, MODE_58);
            run_case(25, 1'b1, 12'd128, MODE_58);
            run_weight_case(5, 8);

            clear_image;
            for (row_index = 2; row_index < 12; row_index = row_index + 1)
                put_row(row_index, 0, MODE_34);
            run_case(26, 1'b1, 12'd128, MODE_34);
            run_weight_case(3, 4);

            clear_image;
            for (row_index = 2; row_index < 12; row_index = row_index + 1)
                put_row(row_index, 0, MODE_44);
            run_case(27, 1'b1, 12'd128, MODE_44);
            run_weight_case(4, 4);

            clear_image;
            for (row_index = 2; row_index < 12; row_index = row_index + 1)
                put_row(row_index, 0, MODE_54);
            run_case(28, 1'b1, 12'd128, MODE_54);
            run_weight_case(5, 4);
            $display("PASS: all six K/W raw reception and signed decode cases");
            $finish;
        end

        clear_image;
        for (row_index = 2; row_index < 12; row_index = row_index + 1)
            put_row(row_index, 0, MODE_34);
        run_case(1, 1'b1, 12'd128, MODE_34);

        clear_image;
        for (row_index = 54; row_index < 64; row_index = row_index + 1)
            put_row(row_index, 18, MODE_38);
        run_case(2, 1'b1, 12'd3474, MODE_38);

        clear_image;
        for (row_index = 2; row_index < 11; row_index = row_index + 1)
            put_row(row_index, 0, MODE_34);
        run_case(3, 1'b0, 12'd128, MODE_34);

        clear_image;
        for (row_index = 2; row_index < 12; row_index = row_index + 1)
            put_row(row_index, 8, MODE_34);
        image[7 * 64 + 8 + 11][0] = ~image[7 * 64 + 8 + 11][0];
        run_case(4, 1'b0, 12'd136, MODE_34);

        clear_image;
        for (row_index = 2; row_index < 7; row_index = row_index + 1)
            put_row(row_index, 8, MODE_34);
        for (row_index = 7; row_index < 12; row_index = row_index + 1)
            put_row(row_index, 9, MODE_34);
        run_case(5, 1'b0, 12'd136, MODE_34);

        clear_image;
        for (row_index = 2; row_index < 7; row_index = row_index + 1)
            put_row(row_index, 8, MODE_34);
        for (row_index = 8; row_index < 13; row_index = row_index + 1)
            put_row(row_index, 8, MODE_34);
        run_case(6, 1'b0, 12'd136, MODE_34);

        clear_image;
        put_row(0, 0, MODE_38);
        for (row_index = 4; row_index < 14; row_index = row_index + 1)
            put_row(row_index, 18, MODE_34);
        run_case(7, 1'b1, 12'd274, MODE_34);

        clear_image;
        for (row_index = 2; row_index < 12; row_index = row_index + 1)
            put_row(row_index, 8, INVALID_K);
        run_case(8, 1'b0, 12'd136, INVALID_K);

        clear_image;
        for (row_index = 2; row_index < 12; row_index = row_index + 1)
            put_row(row_index, 8, INVALID_W);
        run_case(9, 1'b0, 12'd136, INVALID_W);

        clear_image;
        for (row_index = 2; row_index < 13; row_index = row_index + 1)
            put_row(row_index, 8, MODE_34);
        run_case(10, 1'b1, 12'd136, MODE_34);

        clear_image;
        for (row_index = 2; row_index < 7; row_index = row_index + 1)
            put_row(row_index, 8, INVALID_K);
        for (row_index = 7; row_index < 12; row_index = row_index + 1)
            put_row(row_index, 8, {START_C, 11'd0, W_04, STOP_SYMBOL});
        run_case(11, 1'b0, 12'd136, INVALID_K);

        clear_image;
        overlapping_bits = {START_C, 22'd0, STOP_SYMBOL};
        overlapping_bits[30:18] = STOP_SYMBOL;
        for (row_index = 2; row_index < 12; row_index = row_index + 1)
            put_row(row_index, 18, overlapping_bits);
        for (bit_index = 0; bit_index < 11; bit_index = bit_index + 1)
            image[2 * 64 + bit_index] = {7'd0, START_C[10 - bit_index]};
        run_case(12, 1'b0, 12'd146, overlapping_bits);

        clear_image;
        for (row_index = 2; row_index < 12; row_index = row_index + 1)
            put_row(row_index, 8, MODE_44);
        run_case(13, 1'b1, 12'd136, MODE_44);

        clear_image;
        for (row_index = 2; row_index < 12; row_index = row_index + 1)
            put_row(row_index, 8, MODE_48);
        run_case(14, 1'b1, 12'd136, MODE_48);

        clear_image;
        for (row_index = 2; row_index < 12; row_index = row_index + 1)
            put_row(row_index, 8, MODE_54);
        run_case(15, 1'b1, 12'd136, MODE_54);

        clear_image;
        for (row_index = 2; row_index < 12; row_index = row_index + 1)
            put_row(row_index, 8, MODE_58);
        run_case(16, 1'b1, 12'd136, MODE_58);

        clear_image;
        for (row_index = 2; row_index < 7; row_index = row_index + 1)
            put_row(row_index, 8, MODE_34);
        for (row_index = 7; row_index < 12; row_index = row_index + 1)
            put_row(row_index, 8, MODE_38);
        run_case(17, 1'b0, 12'd136, MODE_34);

        clear_image;
        for (row_index = 2; row_index < 7; row_index = row_index + 1)
            put_row(row_index, 8, MODE_34);
        for (row_index = 8; row_index < 18; row_index = row_index + 1)
            put_row(row_index, 8, MODE_34);
        run_case(18, 1'b1, 12'd520, MODE_34);

        clear_image;
        for (row_index = 2; row_index < 7; row_index = row_index + 1)
            put_row(row_index, 8, MODE_38);
        put_row(7, 8, INVALID_K);
        for (row_index = 8; row_index < 18; row_index = row_index + 1)
            put_row(row_index, 8, MODE_38);
        run_case(19, 1'b1, 12'd520, MODE_38);

        clear_image;
        run_case(20, 1'b0, 12'd0, 46'd0);

        clear_image;
        for (row_index = 54; row_index < 64; row_index = row_index + 1)
            put_row(row_index, 18, INVALID_K);
        run_case(21, 1'b0, 12'd3474, INVALID_K);

        clear_image;
        for (row_index = 55; row_index < 64; row_index = row_index + 1)
            put_row(row_index, 18, MODE_34);
        run_case(22, 1'b0, 12'd3538, MODE_34);

        $display("PASS: all height/config cases; legal K/W or zero/zero with invalid finish");
        $finish;
    end

    initial begin
        #3000000;
        $fatal(1, "Timeout waiting for height tests");
    end
endmodule

module public_config_tb;
    testbed u_testbed();
    integer configuration_count = 0;
    reg [15:0] captured_config;

    always @(negedge u_testbed.clk) begin
        #1;
        if (u_testbed.rst_n === 1'b1) begin
            case ({u_testbed.out_valid4, u_testbed.out_valid3,
                   u_testbed.out_valid2, u_testbed.out_valid1})
                4'b0000: begin
                    if (configuration_count != 0 &&
                        {u_testbed.out_data1, u_testbed.out_data2} !== captured_config)
                        $fatal(1, "Public configuration changed without valid");
                end
                4'b0011: begin
                    configuration_count = configuration_count + 1;
                    if (configuration_count != 1)
                        $fatal(1, "Public configuration repeated or valid lasted multiple cycles");
                    captured_config = {u_testbed.out_data1, u_testbed.out_data2};
                    if (u_testbed.in_valid !== 1'b0)
                        $fatal(1, "Public input and configuration valid overlap");
                end
                default: $fatal(1, "Public configuration valid pattern is invalid or unknown");
            endcase
            if ({u_testbed.out_data3, u_testbed.out_data4} !== 16'd0)
                $fatal(1, "Public unused configuration data must be zero");
            if (u_testbed.exe_finish !== 1'b0)
                $fatal(1, "Valid public configuration must not finish before convolution");
        end
    end

    initial begin
        wait (u_testbed.config_done === 1'b1);
        #1;
        if (u_testbed.config_errors != 0)
            $fatal(1, "Official public configuration comparison failed");
        wait (u_testbed.u_core.scan_done === 1'b1);
        repeat (4) @(negedge u_testbed.clk);
        #2;
        if (configuration_count != 1 || u_testbed.protocol_errors != 0)
            $fatal(1, "Public configuration count or protocol check failed");
        $display("PASS: public configuration only, K=%0d W=%0d, one-cycle valid, scan drained, finish=0",
                 captured_config[15:8], captured_config[7:0]);
        $finish;
    end

    initial begin
        #100000;
        $fatal(1, "Timeout waiting for public configuration validation");
    end
endmodule