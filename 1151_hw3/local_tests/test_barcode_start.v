`timescale 1ns/1ps

module reader_mac_tb #(
    parameter WALK_LOCATION = 0,
    parameter CORE_MEMORY = 0,
    parameter AUTO_FIRST = 0
);
    localparam MEMORY_WORDS = WALK_LOCATION ? 4096 : 96;
    reg clk = 1'b0;
    reg rst_n = 1'b1;
    reg start = 1'b0;
    reg [2:0] mode = 3'd0;
    reg loaded = 1'b0;
    reg input_valid = 1'b0;
    reg [31:0] input_data = 32'd0;
    reg preload = 1'b1;
    reg [11:0] preload_addr = 12'd0;
    reg [7:0] preload_data = 8'd0;
    reg [12:0] location;
    reg [5:0] output_row = 6'd0;
    reg [5:0] output_col = 6'd0;
    reg [12:0] expected_location;
    wire [7:0] memory_q;
    integer accepted_count = 0;
    integer consumed_count = 0;
    integer read_count = 0;
    integer expected_sum = 0;
    integer expected_terms = 0;
    integer expected_reads = 0;
    integer expected_result;
    integer term_index;
    integer address;
    integer pixel_value;
    integer raw_weight;
    integer numerator;
    integer selected_k;
    integer selected_w;
    integer preload_index;
    integer wait_cycles;
    integer case_count = 0;
    integer point_index;
    integer scan_pixels = 0;
    integer scan_tail_cycles = 0;
    integer start_count = 0;
    integer result_count = 0;

    function [7:0] image_byte;
        input integer index;
        begin
            image_byte = (index * 37 + 19) % 256;
        end
    endfunction

    task load_core_image;
        begin
            for (preload_index = 0; preload_index < 4096; preload_index = preload_index + 4) begin
                @(negedge clk);
                wait_cycles = 0;
                while (u_core.o_in_ready !== 1'b1 && wait_cycles < 20) begin
                    @(negedge clk);
                    wait_cycles = wait_cycles + 1;
                end
                if (u_core.o_in_ready !== 1'b1)
                    $fatal(1, "FAIL: core SRAM image input timeout");
                input_data = {image_byte(preload_index), image_byte(preload_index + 1),
                              image_byte(preload_index + 2), image_byte(preload_index + 3)};
                input_valid = 1'b1;
                @(posedge clk);
                if (u_core.o_in_ready !== 1'b1)
                    $fatal(1, "FAIL: core SRAM image word not accepted");
                @(negedge clk);
                input_valid = 1'b0;
            end
            while (u_core.image_loaded !== 1'b1)
                @(negedge clk);
            for (preload_index = 0; preload_index < 4096; preload_index = preload_index + 1)
                if (u_core.u_image_sram.mem[preload_index] !== image_byte(preload_index))
                    $fatal(1, "FAIL: core SRAM preload through loader, address=%0d", preload_index);
        end
    endtask

    function [12:0] reference_location;
        input integer origin_row;
        input integer origin_col;
        input integer kernel_size;
        input integer index;
        integer source_row;
        integer source_col;
        integer source_address;
        integer padding;
        begin
            padding = kernel_size == 5 ? 2 : 1;
            source_row = origin_row + index / kernel_size - padding;
            source_col = origin_col + index % kernel_size - padding;
            reference_location = 13'd0;
            if (source_row >= 0 && source_row < 64 && source_col >= 0 && source_col < 64) begin
                source_address = source_row * 64 + source_col;
                reference_location = {1'b1, source_address[11:0]};
            end
        end
    endfunction

    core u_core (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_in_valid(input_valid), .i_in_data(input_data)
    );
    sram_4096x8 u_memory (
        .CLK(clk),
        .CEN(preload ? 1'b0 : u_core.tap_sram_cen),
        .WEN(preload ? 1'b0 : u_core.tap_sram_wen),
        .A(preload ? preload_addr : u_core.tap_sram_addr),
        .D(preload_data), .Q(memory_q)
    );

    always #5 clk = !clk;

    always @(posedge clk) begin
        if (AUTO_FIRST && rst_n) begin
            if (u_core.mac_start !== 1'b0 && u_core.mac_start !== 1'b1)
                $fatal(1, "FAIL: automatic first-point start is X; fill TODO START 1");
            if (u_core.mac_start) begin
                if (u_core.tap_sram_owned !== 1'b1 || u_core.mac_busy !== 1'b0 ||
                    u_core.point_state !== u_core.POINT_START || start_count != 0)
                    $fatal(1, "FAIL: premature or repeated automatic first-point start");
                start_count = start_count + 1;
            end
            #2;
            if (u_core.mac_result_valid) begin
                result_count = result_count + 1;
            end
        end
    end

    always @(negedge clk) begin
        #1;
        if (CORE_MEMORY) begin
            if (u_core.tap_sram_owned !== (rst_n && u_core.image_loaded && loaded && u_core.scan_done))
                $fatal(1, "FAIL: SRAM handoff must wait for image, weights and scan_done; fill TODO SRAM 1");
            if (!u_core.tap_sram_owned) begin
                if (u_core.tap_request_valid !== 1'b0)
                    $fatal(1, "FAIL: reader accepted a request before SRAM handoff");
                if (u_core.sram_cen !== !(rst_n && (u_core.word_pending || u_core.image_loaded)) ||
                    u_core.sram_wen !== !(rst_n && u_core.word_pending) ||
                    u_core.sram_addr !== (u_core.image_loaded ? u_core.read_addr : u_core.write_addr))
                    $fatal(1, "FAIL: loader/scanner SRAM controls changed before handoff");
            end else begin
                if (u_core.sram_cen !== u_core.tap_sram_cen)
                    $fatal(1, "FAIL: SRAM reader CEN mux; fill TODO SRAM 2");
                if (u_core.sram_wen !== 1'b1 || u_core.sram_wen !== u_core.tap_sram_wen)
                    $fatal(1, "FAIL: SRAM reader WEN mux; fill TODO SRAM 3");
                if (u_core.sram_addr !== u_core.tap_sram_addr)
                    $fatal(1, "FAIL: SRAM reader address mux; fill TODO SRAM 4");
            end
        end
    end

    always @(posedge clk) begin
        if (CORE_MEMORY && rst_n) begin
            if (u_core.pixel_valid) begin
                pixel_value = image_byte(scan_pixels);
                if (u_core.pixel_addr !== scan_pixels || u_core.pixel_lsb !== (pixel_value & 1))
                    $fatal(1, "FAIL: SRAM handoff corrupted scanner pixel/LSB, index=%0d", scan_pixels);
                scan_pixels = scan_pixels + 1;
            end
            if (u_core.read_finished && !u_core.scan_done)
                scan_tail_cycles = scan_tail_cycles + 1;
        end
    end

    always @* begin
        location = 13'd0;
        if (u_core.mac_term_index % 3 != 0)
            location = {1'b1, (12'd64 + u_core.mac_term_index)};
    end

    always @(posedge clk) begin
        if (rst_n && !preload) begin
            if (WALK_LOCATION && u_core.mac_busy) begin
                expected_location = reference_location(output_row, output_col, selected_k, consumed_count);
                if (u_core.tap_location !== expected_location)
                    $fatal(1, "FAIL: tap location, K=%0d output=(%0d,%0d) term=%0d got=%h expected=%h; fill TODO TAP 1", selected_k, output_row, output_col, consumed_count, u_core.tap_location, expected_location);
                if (u_core.tap_row !== consumed_count / selected_k ||
                    u_core.tap_col !== consumed_count % selected_k)
                    $fatal(1, "FAIL: tap coordinates advanced early or in wrong order; fill TODO TAP 2-4");
            end
            if (u_core.mac_busy && u_core.tap_request_valid !== 1'b0 &&
                u_core.tap_request_valid !== 1'b1)
                $fatal(1, "FAIL: reader/MAC request gate is X; fill TODO PENDING 1");
            if (u_core.tap_pending === 1'b1 && u_core.tap_request_valid !== 1'b0)
                $fatal(1, "FAIL: reader/MAC reissued an outstanding item");
            if (u_core.tap_request_valid && u_core.tap_request_ready) begin
                if (u_core.tap_pending !== 1'b0 ||
                    u_core.mac_term_index !== accepted_count ||
                    accepted_count != consumed_count)
                    $fatal(1, "FAIL: reader/MAC duplicated request or wrong index");
                accepted_count = accepted_count + 1;
            end
            if (CORE_MEMORY ? (u_core.tap_sram_owned && !u_core.sram_cen) : !u_core.tap_sram_cen) begin
                if (u_core.tap_sram_wen !== 1'b1)
                    $fatal(1, "FAIL: reader/MAC wrote SRAM");
                read_count = read_count + 1;
            end
            if (u_core.mac_busy && u_core.mac_pixel_valid) begin
                if (u_core.tap_pending !== 1'b1 ||
                    accepted_count != consumed_count + 1 ||
                    u_core.mac_term_index !== consumed_count)
                    $fatal(1, "FAIL: reader/MAC response without matching request");
                address = 64 + consumed_count;
                pixel_value = consumed_count % 3 == 0 ? 0 : (address * 37 + 19) % 256;
                if (WALK_LOCATION) begin
                    expected_location = reference_location(output_row, output_col, selected_k, consumed_count);
                    address = expected_location[11:0];
                    pixel_value = expected_location[12] ? (address * 37 + 19) % 256 : 0;
                end
                raw_weight = u_core.weight_mem[consumed_count];
                numerator = raw_weight >= 128 ? raw_weight - 256 : raw_weight;
                if (u_core.mac_pixel_data !== pixel_value)
                    $fatal(1, "FAIL: reader/MAC delayed pixel or padding, term=%0d", consumed_count);
                expected_sum = expected_sum + pixel_value * numerator;
                consumed_count = consumed_count + 1;
            end
            #2;
            if (u_core.mac_sum !== expected_sum)
                $fatal(1, "FAIL: reader/MAC sum changed without the correct response");
            if (u_core.mac_busy) begin
                if (u_core.tap_pending !== (accepted_count != consumed_count))
                    $fatal(1, "FAIL: reader/MAC pending state, accepted=%0d consumed=%0d", accepted_count, consumed_count);
                if (u_core.mac_term_index !== consumed_count)
                    $fatal(1, "FAIL: reader/MAC index advanced early");
                if (WALK_LOCATION && (u_core.mac_kernel_size !== selected_k ||
                    u_core.tap_row !== consumed_count / selected_k ||
                    u_core.tap_col !== consumed_count % selected_k))
                    $fatal(1, "FAIL: tap row/column must follow consumed index; fill TODO TAP 2-4");
            end else if (WALK_LOCATION && u_core.mac_result_valid) begin
                if (u_core.tap_row !== selected_k - 1 || u_core.tap_col !== selected_k - 1)
                    $fatal(1, "FAIL: final tap coordinates did not hold at the last term");
            end
        end
    end

    task run_point;
        input integer kernel_size;
        input integer precision;
        begin
            @(negedge clk);
            if (AUTO_FIRST) begin
                rst_n = 1'b0;
                preload = 1'b1;
                loaded = 1'b0;
                scan_pixels = 0;
                scan_tail_cycles = 0;
                start_count = 0;
                result_count = 0;
                #2;
                if (u_core.point_state !== u_core.POINT_WAIT || u_core.mac_start !== 1'b0 ||
                    u_core.mac_busy !== 1'b0 || u_core.tap_request_valid !== 1'b0)
                    $fatal(1, "FAIL: first-point asynchronous reset; fill TODO START 2");
            end
            mode = (kernel_size - 3) * 2 + (precision == 8 ? 2 : 1);
            loaded = AUTO_FIRST ? 1'b0 : 1'b1;
            expected_terms = kernel_size * kernel_size;
            accepted_count = 0;
            consumed_count = 0;
            read_count = 0;
            expected_sum = 0;
            expected_reads = expected_terms - (expected_terms + 2) / 3;
            if (WALK_LOCATION)
                expected_reads = 0;
            for (term_index = 0; term_index < expected_terms; term_index = term_index + 1) begin
                u_core.weight_mem[term_index] = precision == 4 ?
                    ((term_index * 5 + 7) % 16) * 16 : (term_index * 71 + 19) % 256;
                if (WALK_LOCATION) begin
                    expected_location = reference_location(output_row, output_col, kernel_size, term_index);
                    if (expected_location[12])
                        expected_reads = expected_reads + 1;
                end
            end
            if (AUTO_FIRST) begin
                @(negedge clk);
                rst_n = 1'b1;
                if (precision == 4)
                    loaded = 1'b1;
                load_core_image;
                preload = 1'b0;
                if (precision == 8) begin
                    wait_cycles = 0;
                    while (u_core.scan_done !== 1'b1 && wait_cycles < 6000) begin
                        @(negedge clk);
                        wait_cycles = wait_cycles + 1;
                    end
                    if (u_core.scan_done !== 1'b1)
                        $fatal(1, "FAIL: automatic first-point scanner timeout");
                    repeat (3) @(negedge clk);
                    if (start_count != 0 || u_core.mac_busy !== 1'b0 ||
                        u_core.point_state !== u_core.POINT_WAIT)
                        $fatal(1, "FAIL: automatic start before weights are loaded");
                    loaded = 1'b1;
                end
            end else begin
                start = 1'b1;
                @(negedge clk);
                start = 1'b0;
            end
            wait_cycles = 0;
            while (u_core.mac_result_valid !== 1'b1 && wait_cycles < (CORE_MEMORY ? 6000 : 200)) begin
                @(negedge clk);
                wait_cycles = wait_cycles + 1;
            end
            expected_result = expected_sum < 0 ? 0 : (expected_sum + 64) / 128;
            if (expected_result > 255)
                expected_result = 255;
            if (u_core.mac_result_valid !== 1'b1 || u_core.mac_result !== expected_result ||
                u_core.mac_busy !== 1'b0 || u_core.tap_pending !== 1'b0 ||
                accepted_count != expected_terms || consumed_count != expected_terms ||
                read_count != expected_reads)
                $fatal(1, "FAIL: reader/MAC final counts or result, K=%0d W=%0d", kernel_size, precision);
            if (AUTO_FIRST) begin
                if (start_count != 1 || result_count != 1 ||
                    u_core.mac_start !== 1'b0 || scan_pixels != 4096 || scan_tail_cycles == 0 ||
                    u_core.mac_output_row !== 6'd0 || u_core.mac_output_col !== 6'd0)
                    $fatal(1, "FAIL: automatic first-point prefix counts or position");
                for (preload_index = 0; preload_index < 4096; preload_index = preload_index + 1)
                    if (u_core.u_image_sram.mem[preload_index] !== image_byte(preload_index))
                        $fatal(1, "FAIL: automatic first point modified image SRAM");
            end else begin
                repeat (3) @(negedge clk);
                if (u_core.mac_result_valid !== 1'b0 || accepted_count != expected_terms ||
                    consumed_count != expected_terms || u_core.mac_result !== expected_result)
                    $fatal(1, "FAIL: reader/MAC extra idle request or repeated result");
            end
            case_count = case_count + 1;
        end
    endtask

    initial begin
        if (!AUTO_FIRST)
            force u_core.mac_start = start;
        force u_core.track_mode = mode;
        force u_core.weights_loaded = loaded;
        if (!CORE_MEMORY)
            force u_core.tap_sram_owned = 1'b1;
        if (WALK_LOCATION) begin
            if (!AUTO_FIRST) begin
                force u_core.mac_output_row = output_row;
                force u_core.mac_output_col = output_col;
            end
        end else begin
            force u_core.tap_location = location;
        end
        if (!CORE_MEMORY)
            force u_core.tap_sram_q = memory_q;
        #1;
        rst_n = 1'b0;
        #2;
        if (u_core.tap_pending !== 1'b0 || u_core.tap_request_valid !== 1'b0)
            $fatal(1, "FAIL: reader/MAC asynchronous reset");
        if (WALK_LOCATION && (u_core.tap_row !== 3'd0 || u_core.tap_col !== 3'd0))
            $fatal(1, "FAIL: tap coordinate asynchronous reset");
        if (AUTO_FIRST) begin
            if (u_core.point_state !== u_core.POINT_WAIT)
                $fatal(1, "FAIL: initial point-controller reset");
            for (selected_k = 3; selected_k <= 5; selected_k = selected_k + 1)
                for (selected_w = 4; selected_w <= 8; selected_w = selected_w + 4)
                    run_point(selected_k, selected_w);
            $display("PASS: automatic first-point prefix, 6 modes, early/late weights, reset, real SRAM and intact image; later points not checked");
            $finish;
        end
        if (CORE_MEMORY) begin
            @(negedge clk);
            loaded = 1'b1;
            rst_n = 1'b1;
            load_core_image;
        end else begin
            for (preload_index = 0; preload_index < MEMORY_WORDS; preload_index = preload_index + 1) begin
                @(negedge clk);
                preload_addr = preload_index;
                preload_data = (preload_index * 37 + 19) % 256;
            end
        end
        @(negedge clk);
        preload = 1'b0;
        rst_n = 1'b1;
        if (CORE_MEMORY) begin
            selected_k = 3;
            selected_w = 4;
            if (u_core.scan_done !== 1'b0)
                $fatal(1, "FAIL: handoff test did not start during scanning");
            run_point(3, 4);
            if (scan_pixels != 4096 || scan_tail_cycles == 0)
                $fatal(1, "FAIL: full scanner and its pending tail were not covered");
            @(negedge clk);
            loaded = 1'b0;
            repeat (3) @(negedge clk);
            if (u_core.tap_sram_owned !== 1'b0)
                $fatal(1, "FAIL: SRAM handoff ignored missing weights");
        end
        for (selected_k = 3; selected_k <= 5; selected_k = selected_k + 1)
            for (selected_w = 4; selected_w <= 8; selected_w = selected_w + 4) begin
                if (WALK_LOCATION) begin
                    for (point_index = 0; point_index < 6; point_index = point_index + 1) begin
                        case (point_index)
                            0: begin output_row = 0; output_col = 0; end
                            1: begin output_row = 0; output_col = 63; end
                            2: begin output_row = 63; output_col = 0; end
                            3: begin output_row = 63; output_col = 63; end
                            4: begin output_row = 20; output_col = 21; end
                            5: begin output_row = 1; output_col = 1; end
                        endcase
                        run_point(selected_k, selected_w);
                    end
                end else begin
                    run_point(selected_k, selected_w);
                end
            end
        for (preload_index = 0; preload_index < MEMORY_WORDS; preload_index = preload_index + 1) begin
            if (CORE_MEMORY) begin
                if (u_core.u_image_sram.mem[preload_index] !== image_byte(preload_index))
                    $fatal(1, "FAIL: reader/MAC modified core image SRAM");
            end else if (u_memory.mem[preload_index] !== (preload_index * 37 + 19) % 256)
                $fatal(1, "FAIL: reader/MAC modified memory");
        end
        if (CORE_MEMORY)
            $display("PASS: core SRAM handoff %0d points, loader, 4096 scanner pixels/tail, delayed requests, mux, reader/MAC and intact image", case_count);
        else if (WALK_LOCATION)
            $display("PASS: tap walk %0d points, row-major coordinates, padding, reader/MAC sums and intact SRAM", case_count);
        else
            $display("PASS: reader/MAC %0d modes, one request per term, mixed padding/reads, pending, sums and intact SRAM", case_count);
        $finish;
    end

    initial begin
        #(AUTO_FIRST ? 1000000 : 250000);
        $fatal(1, "FAIL: reader/MAC watchdog");
    end
endmodule

module tap_walk_tb;
    reader_mac_tb #(.WALK_LOCATION(1)) u_test ();
endmodule

module sram_handoff_tb;
    reader_mac_tb #(.WALK_LOCATION(1), .CORE_MEMORY(1)) u_test ();
endmodule

module auto_first_point_tb;
    reader_mac_tb #(.WALK_LOCATION(1), .CORE_MEMORY(1), .AUTO_FIRST(1)) u_test ();
endmodule

module point_mac_tb;
    reg clk = 1'b0;
    reg rst_n = 1'b1;
    reg start = 1'b0;
    reg response_valid = 1'b0;
    reg [7:0] response_data = 8'd0;
    reg [2:0] mode = 3'd0;
    reg loaded = 1'b0;
    integer expected_sum;
    integer term_count;
    integer term_index;
    integer raw_weight;
    integer weight_numerator;
    integer pixel_value;
    integer expected_result;
    integer kernel_size;
    integer precision;
    integer pattern;
    integer case_count = 0;

    core u_core (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_in_valid(1'b0), .i_in_data(32'd0)
    );

    always #5 clk = !clk;

    task check_reset;
        begin
            if (u_core.mac_busy !== 1'b0 || u_core.mac_term_index !== 5'd0 ||
                u_core.mac_sum !== 21'sd0 || u_core.mac_result !== 8'd0 ||
                u_core.mac_result_valid !== 1'b0)
                $fatal(1, "FAIL: point MAC asynchronous reset");
        end
    endtask

    task run_point;
        input integer selected_k;
        input integer selected_w;
        input integer selected_pattern;
        begin
            term_count = selected_k * selected_k;
            mode = (selected_k - 3) * 2 + (selected_w == 8 ? 2 : 1);
            loaded = 1'b1;
            expected_sum = 0;
            for (term_index = 0; term_index < term_count; term_index = term_index + 1) begin
                if (selected_pattern == 0) begin
                    raw_weight = 0;
                    if (term_index == 0)
                        raw_weight = 8'h40;
                    if (term_index == term_count - 1)
                        raw_weight = selected_w == 4 ? 8'h10 : 8'h01;
                end else begin
                    raw_weight = selected_w == 4 ? ((term_index * 5 + 7) % 16) * 16 :
                                                  (term_index * 71 + 19) % 256;
                end
                u_core.weight_mem[term_index] = raw_weight;
            end

            @(negedge clk);
            start = 1'b1;
            @(posedge clk);
            #2;
            if (u_core.mac_busy !== 1'b1 || u_core.mac_term_index !== 5'd0 ||
                u_core.mac_sum !== 21'sd0 || u_core.mac_result_valid !== 1'b0)
                $fatal(1, "FAIL: point MAC start K=%0d W=%0d", selected_k, selected_w);
            @(negedge clk);
            start = 1'b0;

            for (term_index = 0; term_index < term_count; term_index = term_index + 1) begin
                response_valid = 1'b0;
                response_data = 8'hff;
                @(posedge clk);
                #2;
                if (u_core.mac_term_index !== term_index[4:0] ||
                    u_core.mac_sum !== expected_sum || u_core.mac_busy !== 1'b1 ||
                    u_core.mac_result_valid !== 1'b0)
                    $fatal(1, "FAIL: point MAC advanced during gap, term=%0d", term_index);

                raw_weight = u_core.weight_mem[term_index];
                weight_numerator = raw_weight >= 128 ? raw_weight - 256 : raw_weight;
                if (selected_pattern == 0) begin
                    pixel_value = 0;
                    if (term_index == 0)
                        pixel_value = 2;
                    if (term_index == term_count - 1)
                        pixel_value = selected_w == 4 ? 4 : 64;
                end else begin
                    pixel_value = (term_index * 37 + 43) % 256;
                end
                @(negedge clk);
                response_data = pixel_value;
                response_valid = 1'b1;
                start = 1'b1;
                #1;
                if (u_core.mac_product !== pixel_value * weight_numerator ||
                    u_core.mac_next_sum !== expected_sum + pixel_value * weight_numerator)
                    $fatal(1, "FAIL: point MAC pixel/weight pairing or next sum, K=%0d W=%0d term=%0d", selected_k, selected_w, term_index);
                expected_sum = expected_sum + pixel_value * weight_numerator;
                @(posedge clk);
                #2;
                if (u_core.mac_sum !== expected_sum)
                    $fatal(1, "FAIL: point MAC stored sum, term=%0d", term_index);
                if (term_index < term_count - 1) begin
                    if (u_core.mac_term_index !== (term_index + 1) ||
                        u_core.mac_busy !== 1'b1 || u_core.mac_result_valid !== 1'b0)
                        $fatal(1, "FAIL: point MAC early completion or index, term=%0d", term_index);
                end else begin
                    expected_result = expected_sum < 0 ? 0 : (expected_sum + 64) / 128;
                    if (expected_result > 255)
                        expected_result = 255;
                    if (u_core.mac_result !== expected_result ||
                        u_core.mac_result_valid !== 1'b1 || u_core.mac_busy !== 1'b0 ||
                        u_core.mac_term_index !== term_index[4:0])
                        $fatal(1, "FAIL: point MAC final result, K=%0d W=%0d pattern=%0d", selected_k, selected_w, selected_pattern);
                end
                @(negedge clk);
                start = 1'b0;
                response_valid = 1'b0;
            end

            response_valid = 1'b1;
            response_data = 8'hff;
            @(posedge clk);
            #2;
            if (u_core.mac_result_valid !== 1'b0 || u_core.mac_busy !== 1'b0 ||
                u_core.mac_sum !== expected_sum || u_core.mac_result !== expected_result)
                $fatal(1, "FAIL: point MAC extra idle response or result pulse");
            @(negedge clk);
            response_valid = 1'b0;
            case_count = case_count + 1;
        end
    endtask

    initial begin
        force u_core.mac_start = start;
        force u_core.mac_pixel_valid = response_valid;
        force u_core.mac_pixel_data = response_data;
        force u_core.track_mode = mode;
        force u_core.weights_loaded = loaded;
        #1;
        rst_n = 1'b0;
        #2;
        check_reset;
        @(negedge clk);
        rst_n = 1'b1;
        start = 1'b1;
        @(posedge clk);
        #2;
        if (u_core.mac_busy !== 1'b0)
            $fatal(1, "FAIL: point MAC started without loaded weights");
        @(negedge clk);
        start = 1'b0;
        for (kernel_size = 3; kernel_size <= 5; kernel_size = kernel_size + 1)
            for (precision = 4; precision <= 8; precision = precision + 4)
                for (pattern = 0; pattern < 2; pattern = pattern + 1)
                    run_point(kernel_size, precision, pattern);

        start = 1'b1;
        @(posedge clk);
        #2;
        if (u_core.mac_busy !== 1'b1)
            $fatal(1, "FAIL: point MAC reset setup did not start");
        rst_n = 1'b0;
        start = 1'b0;
        #2;
        check_reset;
        @(negedge clk);
        rst_n = 1'b1;
        run_point(3, 8, 0);
        $display("PASS: point MAC %0d cases, six modes, gaps, busy start rejection, last term, result pulse and reset recovery", case_count);
        $finish;
    end

    initial begin
        #100000;
        $fatal(1, "FAIL: point MAC watchdog");
    end
endmodule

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
                          parameter CONTROL_ONLY = 0, parameter MULTIPLY_ONLY = 0,
                          parameter ACCUMULATE_ONLY = 0, parameter ROUND_ONLY = 0,
                          parameter CHAIN_ONLY = 0, parameter LOCATION_ONLY = 0);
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

    task check_source_location;
        input integer output_row;
        input integer output_col;
        input integer kernel_size;
        input integer kernel_row;
        input integer kernel_col;
        integer pad_reference;
        integer padded_row;
        integer padded_col;
        integer address_reference;
        reg inside_reference;
        reg [12:0] expected_location;
        reg [12:0] actual_location;
        begin
            pad_reference = kernel_size == 5 ? 2 : 1;
            padded_row = output_row + kernel_row;
            padded_col = output_col + kernel_col;
            inside_reference =
                (kernel_size == 3 || kernel_size == 4 || kernel_size == 5) &&
                kernel_row < kernel_size && kernel_col < kernel_size &&
                padded_row >= pad_reference && padded_row < pad_reference + 64 &&
                padded_col >= pad_reference && padded_col < pad_reference + 64;
            address_reference = 0;
            if (inside_reference)
                address_reference = (padded_row - pad_reference) * 64 +
                                    padded_col - pad_reference;
            expected_location = {inside_reference, address_reference[11:0]};
            actual_location = u_core.source_pixel_location(
                output_row[5:0], output_col[5:0], kernel_size[7:0],
                kernel_row[2:0], kernel_col[2:0]);
            if (actual_location !== expected_location)
                $fatal(1, "LOCATION K%0d output=(%0d,%0d) tap=(%0d,%0d): expected inside=%b addr=%0d, got inside=%b addr=%0d; check source_pixel_location TODOs",
                       kernel_size, output_row, output_col, kernel_row, kernel_col,
                       inside_reference, address_reference,
                       actual_location[12], actual_location[11:0]);
        end
    endtask

    task check_source_locations;
        integer kernel_size;
        integer output_row;
        integer output_col;
        integer kernel_row;
        integer kernel_col;
        integer case_count;
        begin
            check_source_location(0, 0, 3, 0, 0);
            check_source_location(0, 0, 4, 2, 3);
            check_source_location(63, 63, 5, 4, 4);
            check_source_location(63, 63, 3, 1, 1);
            check_source_location(0, 5, 3, 0, 1);
            check_source_location(5, 0, 3, 1, 0);
            check_source_location(63, 0, 4, 2, 1);
            check_source_location(0, 63, 4, 1, 2);
            $display("PASS: eight directed source locations, negative/64/65 coordinates, address 66/4095");

            case_count = 0;
            for (kernel_size = 3; kernel_size <= 5; kernel_size = kernel_size + 1) begin
                for (output_row = 0; output_row < 64; output_row = output_row + 1)
                    for (output_col = 0; output_col < 64; output_col = output_col + 1)
                        for (kernel_row = 0; kernel_row < kernel_size; kernel_row = kernel_row + 1)
                            for (kernel_col = 0; kernel_col < kernel_size; kernel_col = kernel_col + 1) begin
                                check_source_location(output_row, output_col, kernel_size, kernel_row, kernel_col);
                                case_count = case_count + 1;
                            end
                $display("PASS: K%0d source locations, all 4096 output positions and %0d window taps",
                         kernel_size, kernel_size * kernel_size);
                check_source_location(32, 32, kernel_size, kernel_size, 0);
                check_source_location(32, 32, kernel_size, 0, kernel_size);
            end
            if (case_count != 204800)
                $fatal(1, "LOCATION coverage: expected 204800 legal combinations, got %0d", case_count);

            for (kernel_size = 0; kernel_size < 256; kernel_size = kernel_size + 1)
                if (kernel_size != 3 && kernel_size != 4 && kernel_size != 5)
                    check_source_location(32, 32, kernel_size, 0, 0);
            $display("PASS: source locations, %0d legal combinations, 253 unsupported K values and six invalid taps; no SRAM/clocked MAC verification",
                     case_count);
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

    task check_product;
        input [7:0] pixel;
        input [7:0] raw_weight;
        input [7:0] precision;
        input integer expected_product;
        integer product_integer;
        begin
            product_integer = u_core.multiply_pixel_weight(pixel, raw_weight, precision);
            if (product_integer !== expected_product)
                $fatal(1, "Multiply pixel=%0d W%0d byte=%02h: expected %0d, got %0d",
                       pixel, precision, raw_weight, expected_product, product_integer);
        end
    endtask

    task check_multiply;
        integer pixel_value;
        integer raw_value;
        integer precision;
        integer weight_integer;
        integer expected_product;
        integer case_count;
        begin
            check_product(8'd200, 8'hc0, 8'd4, -12800);
            check_product(8'd200, 8'hf0, 8'd4, -3200);
            check_product(8'd128, 8'h40, 8'd8, 8192);
            check_product(8'd255, 8'h80, 8'd8, -32640);
            check_product(8'd255, 8'h7f, 8'd8, 32385);
            check_product(8'd255, 8'h70, 8'd4, 28560);
            check_product(8'd255, 8'h00, 8'd8, 0);
            $display("PASS: directed multiply, 200*C0(W4)=-12800, 200*F0(W4)=-3200");
            $display("PASS: pixel 128/255, zero, positive/negative extremes, signed 16-bit range");
            for (precision = 4; precision <= 8; precision = precision + 4) begin
                case_count = 0;
                for (pixel_value = 0; pixel_value < 256; pixel_value = pixel_value + 1) begin
                    for (raw_value = 0; raw_value < 256;
                         raw_value = raw_value + (precision == 4 ? 16 : 1)) begin
                        if (precision == 4) begin
                            weight_integer = raw_value / 16;
                            if (weight_integer >= 8) weight_integer = weight_integer - 16;
                            weight_integer = weight_integer * 16;
                        end else begin
                            weight_integer = raw_value;
                            if (weight_integer >= 128) weight_integer = weight_integer - 256;
                        end
                        expected_product = pixel_value * weight_integer;
                        check_product(pixel_value[7:0], raw_value[7:0], precision[7:0], expected_product);
                        case_count = case_count + 1;
                    end
                end
                $display("PASS: W%0d multiply, all 256 pixels, %0d legal input combinations",
                         precision, case_count);
            end
        end
    endtask

    task add_and_check;
        input integer product_value;
        inout signed [20:0] running_sum;
        inout integer reference_sum;
        integer actual_sum;
        begin
            reference_sum = reference_sum + product_value;
            actual_sum = u_core.accumulate_product(running_sum, product_value[15:0]);
            if (actual_sum !== reference_sum)
                $fatal(1, "Accumulate sum=%0d product=%0d: expected %0d, got %0d",
                       running_sum, product_value, reference_sum, actual_sum);
            running_sum = actual_sum[20:0];
        end
    endtask

    task check_accumulate;
        reg signed [20:0] running_sum;
        integer reference_sum;
        integer kernel;
        integer precision;
        integer pattern;
        integer term_index;
        integer positive_product;
        integer product_value;
        integer seed_index;
        integer seed_sum;
        integer case_count;
        begin
            running_sum = 21'sd0;
            reference_sum = 0;
            add_and_check(-12800, running_sum, reference_sum);
            add_and_check(-3200, running_sum, reference_sum);
            add_and_check(6400, running_sum, reference_sum);
            if (running_sum !== -9600)
                $fatal(1, "Directed accumulated result is not -9600");
            $display("PASS: sequential sums 0 -> -12800 -> -16000 -> -9600");

            running_sum = 21'sd0;
            reference_sum = 0;
            add_and_check(1, running_sum, reference_sum);
            add_and_check(-1, running_sum, reference_sum);
            add_and_check(0, running_sum, reference_sum);
            $display("PASS: caller starts a fresh sum at zero, +1/-1 cancellation and zero product");

            for (kernel = 3; kernel <= 5; kernel = kernel + 1) begin
                for (precision = 4; precision <= 8; precision = precision + 4) begin
                    positive_product = precision == 4 ? 28560 : 32385;
                    for (pattern = 0; pattern < 3; pattern = pattern + 1) begin
                        running_sum = 21'sd0;
                        reference_sum = 0;
                        for (term_index = 0; term_index < kernel * kernel;
                             term_index = term_index + 1) begin
                            case (pattern)
                                0: product_value = positive_product;
                                1: product_value = -32640;
                                2: product_value = term_index % 2 == 0 ?
                                                   positive_product : -positive_product;
                            endcase
                            add_and_check(product_value, running_sum, reference_sum);
                        end
                        $display("PASS: K%0d W%0d pattern=%0d, %0d terms, sum=%0d",
                                 kernel, precision, pattern, kernel * kernel, running_sum);
                    end
                end
            end

            case_count = 0;
            for (seed_index = 0; seed_index < 5; seed_index = seed_index + 1) begin
                case (seed_index)
                    0: seed_sum = -783360;
                    1: seed_sum = -1;
                    2: seed_sum = 0;
                    3: seed_sum = 1;
                    4: seed_sum = 777240;
                endcase
                for (product_value = -32768; product_value <= 32767;
                     product_value = product_value + 1) begin
                    running_sum = seed_sum[20:0];
                    reference_sum = seed_sum;
                    add_and_check(product_value, running_sum, reference_sum);
                    case_count = case_count + 1;
                end
            end
            $display("PASS: all signed 16-bit products at five sum seeds, %0d additions", case_count);
        end
    endtask

    task check_round_value;
        input integer sum_value;
        integer magnitude_reference;
        integer rounded_reference;
        integer expected_output;
        reg [7:0] actual_output;
        begin
            magnitude_reference = sum_value < 0 ? -sum_value : sum_value;
            rounded_reference = magnitude_reference / 128;
            if (magnitude_reference % 128 >= 64)
                rounded_reference = rounded_reference + 1;
            if (sum_value < 0)
                rounded_reference = -rounded_reference;
            if (rounded_reference < 0)
                expected_output = 0;
            else if (rounded_reference > 255)
                expected_output = 255;
            else
                expected_output = rounded_reference;
            actual_output = u_core.round_and_clamp(sum_value[20:0]);
            if (actual_output !== expected_output)
                $fatal(1, "Round/clamp sum=%0d: reference rounded=%0d, expected output=%0d, got %0d",
                       sum_value, rounded_reference, expected_output, actual_output);
        end
    endtask

    task check_round_clamp;
        integer sum_value;
        integer case_count;
        begin
            check_round_value(160);
            check_round_value(192);
            check_round_value(-192);
            check_round_value(0);
            check_round_value(63);
            check_round_value(64);
            check_round_value(32575);
            check_round_value(32576);
            check_round_value(32704);
            check_round_value(-1048576);
            check_round_value(1048575);
            $display("PASS: directed round/clamp, halves, zero, saturation and 21-bit extremes");
            case_count = 0;
            for (sum_value = -1048576; sum_value <= 1048575; sum_value = sum_value + 1) begin
                check_round_value(sum_value);
                case_count = case_count + 1;
            end
            $display("PASS: round/clamp all signed 21-bit sums, %0d final outputs", case_count);
        end
    endtask

    task check_arithmetic_chain;
        input integer kernel_size;
        input [7:0] precision;
        input integer pattern;
        reg [7:0] sample_pixels [0:24];
        reg [7:0] sample_weights [0:24];
        reg [7:0] arithmetic_precision;
        reg [95:0] pattern_name;
        reg signed [15:0] product;
        reg signed [20:0] running_sum;
        reg [7:0] actual_output;
        integer term_count;
        integer last_index;
        integer term_index;
        integer pixel_integer;
        integer weight_integer;
        integer reference_product;
        integer reference_sum;
        integer magnitude_reference;
        integer rounded_reference;
        integer expected_output;
        integer fixture_sum;
        integer fixture_output;
        begin
            if (kernel_size < 3 || kernel_size > 5 ||
                (precision != 8'd4 && precision != 8'd8))
                $fatal(1, "CHAIN requires K3/K4/K5 and W4/W8");

            // TODO 1: Compute the number of effective terms from kernel_size.
            term_count = kernel_size * kernel_size;
            if (term_count !== kernel_size * kernel_size)
                $fatal(1, "CHAIN K%0d W%0d: fill TODO 1, effective term count", kernel_size, precision);

            // TODO 2: Compute the last effective zero-based index from term_count.
            last_index = term_count - 1;
            if (last_index !== term_count - 1)
                $fatal(1, "CHAIN K%0d W%0d: fill TODO 2, last effective index", kernel_size, precision);

            // TODO 3: Select the precision argument for this invocation, not a fixed W4.
            arithmetic_precision = precision;
            if (arithmetic_precision !== precision)
                $fatal(1, "CHAIN K%0d W%0d: fill TODO 3, arithmetic precision", kernel_size, precision);

            for (term_index = 0; term_index < 25; term_index = term_index + 1) begin
                sample_pixels[term_index] = 8'd0;
                sample_weights[term_index] = 8'd0;
            end
            case (pattern)
                0: begin
                    pattern_name = "half";
                    sample_pixels[0] = 8'd1;
                    sample_pixels[1] = 8'd3;
                    sample_pixels[2] = 8'd2;
                    sample_weights[0] = 8'h40;
                    sample_weights[1] = 8'h40;
                    sample_weights[2] = 8'hc0;
                    if (precision == 8'd4) begin
                        sample_pixels[last_index] = 8'd4;
                        sample_weights[last_index] = 8'h10;
                    end else begin
                        sample_pixels[last_index] = 8'd64;
                        sample_weights[last_index] = 8'h01;
                    end
                    fixture_sum = 192;
                    fixture_output = 2;
                end
                1: begin
                    pattern_name = "zero";
                    for (term_index = 0; term_index < term_count; term_index = term_index + 1)
                        sample_pixels[term_index] = 8'd255;
                    sample_pixels[0] = 8'd0;
                    sample_weights[0] = 8'h80;
                    fixture_sum = 0;
                    fixture_output = 0;
                end
                2: begin
                    pattern_name = "cancellation";
                    sample_pixels[0] = 8'd255;
                    sample_weights[0] = 8'h40;
                    sample_pixels[last_index] = 8'd255;
                    sample_weights[last_index] = 8'hc0;
                    fixture_sum = 0;
                    fixture_output = 0;
                end
                3: begin
                    pattern_name = "negative";
                    for (term_index = 0; term_index < term_count; term_index = term_index + 1) begin
                        sample_pixels[term_index] = 8'd255;
                        sample_weights[term_index] = 8'h80;
                    end
                    fixture_sum = -32640 * term_count;
                    fixture_output = 0;
                end
                4: begin
                    pattern_name = "saturation";
                    for (term_index = 0; term_index < term_count; term_index = term_index + 1) begin
                        sample_pixels[term_index] = 8'd255;
                        sample_weights[term_index] = precision == 8'd4 ? 8'h70 : 8'h7f;
                    end
                    fixture_sum = (precision == 8'd4 ? 28560 : 32385) * term_count;
                    fixture_output = 255;
                end
                default: $fatal(1, "CHAIN unsupported pattern %0d", pattern);
            endcase
            running_sum = 21'sd0;
            reference_sum = 0;

            for (term_index = 0; term_index < term_count; term_index = term_index + 1) begin
                pixel_integer = sample_pixels[term_index];
                if (precision == 8'd4) begin
                    weight_integer = sample_weights[term_index] / 16;
                    if (weight_integer >= 8) weight_integer = weight_integer - 16;
                    weight_integer = weight_integer * 16;
                end else begin
                    weight_integer = sample_weights[term_index];
                    if (weight_integer >= 128) weight_integer = weight_integer - 256;
                end
                reference_product = pixel_integer * weight_integer;
                reference_sum = reference_sum + reference_product;

                product = u_core.multiply_pixel_weight(
                    sample_pixels[term_index],
                    sample_weights[term_index],
                    arithmetic_precision
                );
                if (product !== reference_product)
                          $fatal(1, "CHAIN K%0d W%0d %0s term=%0d product: expected %0d, got %0d",
                              kernel_size, precision, pattern_name, term_index, reference_product, product);

                running_sum = u_core.accumulate_product(running_sum, product);
                if (running_sum !== reference_sum)
                          $fatal(1, "CHAIN K%0d W%0d %0s term=%0d sum: expected %0d, got %0d",
                              kernel_size, precision, pattern_name, term_index, reference_sum, running_sum);
                      $display("CHAIN K%0d W%0d %0s term=%0d RTL product=%0d REF product=%0d RTL sum=%0d REF sum=%0d",
                            kernel_size, precision, pattern_name, term_index, product, reference_product, running_sum, reference_sum);
            end

            magnitude_reference = reference_sum < 0 ? -reference_sum : reference_sum;
            rounded_reference = magnitude_reference / 128;
            if (magnitude_reference % 128 >= 64)
                rounded_reference = rounded_reference + 1;
            if (reference_sum < 0) rounded_reference = -rounded_reference;
            if (rounded_reference < 0) expected_output = 0;
            else if (rounded_reference > 255) expected_output = 255;
            else expected_output = rounded_reference;
            if (reference_sum !== fixture_sum || expected_output !== fixture_output)
                $fatal(1, "CHAIN K%0d W%0d %0s fixture/reference: expected sum=%0d output=%0d, got sum=%0d output=%0d",
                       kernel_size, precision, pattern_name, fixture_sum, fixture_output, reference_sum, expected_output);

            actual_output = u_core.round_and_clamp(running_sum);
            if (actual_output !== expected_output)
                $fatal(1, "CHAIN K%0d W%0d %0s final output: expected %0d, got %0d",
                       kernel_size, precision, pattern_name, expected_output, actual_output);
            $display("PASS: K%0d W%0d %0s arithmetic chain, %0d terms, RTL sum=%0d REF sum=%0d RTL output=%0d REF output=%0d",
                     kernel_size, precision, pattern_name, term_count, running_sum, reference_sum, actual_output, expected_output);
        end
    endtask

    task check_arithmetic_chains;
        integer kernel_size;
        integer precision;
        integer pattern;
        begin
            for (kernel_size = 3; kernel_size <= 5; kernel_size = kernel_size + 1)
                for (precision = 4; precision <= 8; precision = precision + 4)
                    for (pattern = 0; pattern < 5; pattern = pattern + 1)
                        check_arithmetic_chain(kernel_size, precision[7:0], pattern);
            $display("PASS: all six K/W arithmetic chains across five patterns, 30 cases, 500 terms");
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

        if (LOCATION_ONLY) begin
            check_source_locations;
            $finish;
        end

        if (DECODE_ONLY) begin
            check_weight_decode;
            $finish;
        end

        if (MULTIPLY_ONLY) begin
            check_multiply;
            $finish;
        end

        if (ACCUMULATE_ONLY) begin
            check_accumulate;
            $finish;
        end

        if (ROUND_ONLY) begin
            check_round_clamp;
            $finish;
        end

        if (CHAIN_ONLY) begin
            check_arithmetic_chains;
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

module public_config_tb #(
    parameter VERIFY_FIRST = 0,
    parameter VERIFY_OUTPUT = 0,
    parameter VERIFY_IMAGE = 0
);
    testbed u_testbed();
    integer configuration_count = 0;
    reg [15:0] captured_config;
    integer accepted_weight_words = 0;
    integer accepted_starts = 0;
    integer first_results = 0;
    integer first_outputs = 0;
    reg output_due = 1'b0;
    reg [7:0] expected_output_data;
    reg [7:0] held_output_data;
    reg [11:0] expected_output_addr;
    reg [11:0] held_output_addr;
    integer point_cycles = 0;
    integer point_requests = 0;
    integer point_responses = 0;
    integer reference_sum;
    integer reference_result;
    integer terminal_index;

    function integer image_point_sum;
        input integer output_index;
        integer kernel_size;
        integer padding;
        integer term_index;
        integer source_row;
        integer source_col;
        integer raw_weight;
        integer signed_weight;
        begin
            kernel_size = captured_config[15:8];
            padding = (kernel_size == 5) ? 2 : 1;
            image_point_sum = 0;
            for (term_index = 0; term_index < kernel_size * kernel_size;
                 term_index = term_index + 1) begin
                raw_weight = u_testbed.weight_mem[term_index];
                if (captured_config[7:0] == 4)
                    raw_weight = raw_weight / 16 * 16;
                signed_weight = raw_weight >= 128 ? raw_weight - 256 : raw_weight;
                source_row = output_index / 64 + term_index / kernel_size - padding;
                source_col = output_index % 64 + term_index % kernel_size - padding;
                if (source_row >= 0 && source_row < 64 &&
                    source_col >= 0 && source_col < 64)
                    image_point_sum = image_point_sum +
                        u_testbed.image_mem[source_row * 64 + source_col] * signed_weight;
            end
        end
    endfunction

    function integer image_point_result;
        input integer sum;
        integer rounded;
        begin
            rounded = sum < 0 ? -((-sum + 64) / 128) : (sum + 64) / 128;
            image_point_result = rounded < 0 ? 0 : (rounded > 255 ? 255 : rounded);
        end
    endfunction

    always @(posedge u_testbed.clk) begin
        if (VERIFY_FIRST && u_testbed.rst_n === 1'b1) begin
            output_due = u_testbed.u_core.mac_result_valid;
            if (output_due) begin
                expected_output_data = u_testbed.u_core.mac_result;
                expected_output_addr = {u_testbed.u_core.mac_output_row,
                                        u_testbed.u_core.mac_output_col};
                if (VERIFY_IMAGE) begin
                    reference_sum = image_point_sum(first_outputs);
                    reference_result = image_point_result(reference_sum);
                    if (u_testbed.u_core.mac_sum !== reference_sum ||
                        expected_output_data !== reference_result ||
                        expected_output_addr !== first_outputs ||
                        point_requests != captured_config[15:8] * captured_config[15:8] ||
                        point_responses != point_requests)
                        $fatal(1, "Image result/tap count failed at output %0d", first_outputs);
                end
            end
            if (u_testbed.in_valid && u_testbed.in_ready &&
                u_testbed.u_core.image_loaded)
                accepted_weight_words = accepted_weight_words + 1;
            if (u_testbed.u_core.mac_start === 1'bx)
                $fatal(1, "Public first-point start is unknown");
            if (u_testbed.u_core.mac_start) begin
                if (u_testbed.u_core.tap_sram_owned !== 1'b1 ||
                    u_testbed.u_core.mac_busy !== 1'b0 ||
                    u_testbed.u_core.point_state !== u_testbed.u_core.POINT_START ||
                    accepted_starts != (VERIFY_IMAGE ? first_outputs : 0))
                    $fatal(1, "Public first-point start is early or repeated");
                if (VERIFY_IMAGE &&
                    (u_testbed.u_core.mac_output_row !== first_outputs / 64 ||
                     u_testbed.u_core.mac_output_col !== first_outputs % 64 ||
                     first_outputs >= 4096))
                    $fatal(1, "Image start coordinates/count failed; fill TODO POINT 2-6");
                accepted_starts = accepted_starts + 1;
                point_requests = 0;
                point_responses = 0;
            end
            if (VERIFY_IMAGE) begin
                if (u_testbed.u_core.tap_request_valid && u_testbed.u_core.tap_request_ready)
                    point_requests = point_requests + 1;
                if (u_testbed.u_core.mac_busy && u_testbed.u_core.mac_pixel_valid)
                    point_responses = point_responses + 1;
                if (u_testbed.u_core.mac_busy &&
                    {u_testbed.u_core.mac_output_row, u_testbed.u_core.mac_output_col}
                    !== first_outputs)
                    $fatal(1, "Image coordinates changed before result; fill TODO POINT 1");
                if (u_testbed.u_core.mac_start || output_due)
                    point_cycles = 0;
                else if (u_testbed.u_core.tap_sram_owned)
                    point_cycles = point_cycles + 1;
                if (point_cycles > 180)
                    $fatal(1, "Image controller stalled after %0d outputs; fill TODO POINT 1", first_outputs);
            end
            #1;
            if (u_testbed.u_core.mac_result_valid)
                first_results = first_results + 1;
            if (VERIFY_OUTPUT && output_due) begin
                if ({u_testbed.out_valid4, u_testbed.out_valid3,
                     u_testbed.out_valid2, u_testbed.out_valid1} !== 4'b0001)
                    $fatal(1, "Public first output missing or invalid; fill TODO OUTPUT 1");
                if (u_testbed.out_data1 !== expected_output_data)
                    $fatal(1, "Public first output data mismatch; fill TODO OUTPUT 2");
                if (u_testbed.out_addr1 !== (VERIFY_IMAGE ? expected_output_addr : 12'd0))
                    $fatal(1, "Public first output address mismatch; fill TODO OUTPUT 3");
            end else if (VERIFY_OUTPUT && u_testbed.u_core.weights_loaded &&
                         {u_testbed.out_valid4, u_testbed.out_valid3,
                          u_testbed.out_valid2, u_testbed.out_valid1} !== 4'b0000) begin
                $fatal(1, "Public first output is early, repeated or lasts multiple cycles");
            end
            if (VERIFY_IMAGE && u_testbed.exe_finish) begin
                if (accepted_starts != 4096 || first_results != 4096 ||
                    first_outputs != 4096 || u_testbed.output_writes != 4096 ||
                    u_testbed.protocol_errors != 0 || configuration_count != 1 ||
                    u_testbed.u_core.point_state !== u_testbed.u_core.POINT_DONE ||
                    u_testbed.u_core.mac_busy !== 1'b0 ||
                    u_testbed.u_core.tap_pending !== 1'b0 ||
                    u_testbed.u_core.mac_start !== 1'b0 ||
                    u_testbed.u_core.sram_cen !== 1'b1 ||
                    {u_testbed.out_valid4, u_testbed.out_valid3,
                     u_testbed.out_valid2, u_testbed.out_valid1} !== 4'b0000)
                    $fatal(1, "Image finish is early or not idle; fill TODO POINT 2");
                for (terminal_index = 0; terminal_index < 4096; terminal_index = terminal_index + 1) begin
                    if (u_testbed.u_core.u_image_sram.mem[terminal_index] !==
                        u_testbed.image_mem[terminal_index] ||
                        u_testbed.out_mem[terminal_index] !==
                        image_point_result(image_point_sum(terminal_index)))
                        $fatal(1, "Image memory/output capture failed at %0d", terminal_index);
                end
                $display("PASS: image walk K=%0d W=%0d, 4096 ordered starts/results/port-1 writes, independent row-major reference, all image bytes intact, delayed finish; official golden not checked",
                         captured_config[15:8], captured_config[7:0]);
                $finish;
            end
        end
    end

    task verify_public_first_point;
        integer kernel_size;
        integer expected_terms;
        integer term_index;
        integer source_row;
        integer source_col;
        integer padding;
        integer raw_weight;
        integer signed_weight;
        integer expected_sum;
        integer expected_result;
        integer image_index;
        begin
            kernel_size = captured_config[15:8];
            expected_terms = kernel_size * kernel_size;
            padding = (kernel_size == 5) ? 2 : 1;
            wait (u_testbed.u_core.weights_loaded === 1'b1);
            #2;
            if (u_testbed.u_core.weight_total !== expected_terms ||
                u_testbed.u_core.weight_count !== expected_terms ||
                accepted_weight_words != (expected_terms + 3) / 4)
                $fatal(1, "Public weight count or accepted-word count failed");
            expected_sum = 0;
            for (term_index = 0; term_index < expected_terms;
                 term_index = term_index + 1) begin
                if (u_testbed.u_core.weight_mem[term_index] !==
                    u_testbed.weight_mem[term_index])
                    $fatal(1, "Public received weight mismatch at %0d", term_index);
                raw_weight = u_testbed.weight_mem[term_index];
                if (captured_config[7:0] == 4)
                    raw_weight = (raw_weight / 16) * 16;
                signed_weight = (raw_weight >= 128) ? raw_weight - 256 : raw_weight;
                source_row = term_index / kernel_size - padding;
                source_col = term_index % kernel_size - padding;
                if (source_row >= 0 && source_col >= 0 &&
                    source_row < 64 && source_col < 64)
                    expected_sum = expected_sum +
                        u_testbed.image_mem[source_row * 64 + source_col] * signed_weight;
            end
            expected_result = (expected_sum < 0)
                ? -((-expected_sum + 64) / 128) : (expected_sum + 64) / 128;
            if (expected_result < 0)
                expected_result = 0;
            else if (expected_result > 255)
                expected_result = 255;
            wait (u_testbed.u_core.mac_result_valid === 1'b1);
            #2;
            if (u_testbed.u_core.mac_sum !== expected_sum ||
                u_testbed.u_core.mac_result !== expected_result ||
                u_testbed.u_core.mac_term_index !== expected_terms - 1 ||
                u_testbed.u_core.mac_output_row !== 6'd0 ||
                u_testbed.u_core.mac_output_col !== 6'd0)
                $fatal(1, "Public first-point sum/result/location failed, expected sum=%0d result=%0d",
                       expected_sum, expected_result);
            wait (u_testbed.weights_done === 1'b1);
            if (VERIFY_OUTPUT) begin
                wait (u_testbed.out_valid1 === 1'b1);
                @(negedge u_testbed.clk);
            end
            #2;
            if (VERIFY_OUTPUT && (first_outputs != 1 ||
                held_output_data !== expected_result ||
                u_testbed.output_writes != 1 ||
                u_testbed.out_mem[0] !== expected_result))
                $fatal(1, "Public first output count or independently computed result failed");
            if (accepted_starts != 1 || first_results != 1 ||
                u_testbed.u_core.mac_busy !== 1'b0 ||
                u_testbed.u_core.tap_pending !== 1'b0 ||
                u_testbed.u_core.sram_cen !== 1'b1 ||
                u_testbed.in_valid !== 1'b0 || u_testbed.in_ready !== 1'b0)
                $fatal(1, "Public first point repeated or did not become idle");
            for (image_index = 0; image_index < 4096; image_index = image_index + 1)
                if (u_testbed.u_core.u_image_sram.mem[image_index] !==
                    u_testbed.image_mem[image_index])
                    $fatal(1, "Public image changed at %0d", image_index);
        end
    endtask

    always @(negedge u_testbed.clk) begin
        #1;
        if (u_testbed.rst_n === 1'b1) begin
            case ({u_testbed.out_valid4, u_testbed.out_valid3,
                   u_testbed.out_valid2, u_testbed.out_valid1})
                4'b0000: begin
                    if (first_outputs != 0) begin
                        if (u_testbed.out_data1 !== held_output_data ||
                            u_testbed.out_addr1 !== held_output_addr ||
                            u_testbed.out_data2 !== captured_config[7:0])
                            $fatal(1, "Public first output changed without valid");
                    end else if (configuration_count != 0 &&
                        {u_testbed.out_data1, u_testbed.out_data2} !== captured_config)
                        $fatal(1, "Public configuration changed without valid");
                end
                4'b0001: begin
                    if (!VERIFY_FIRST || !output_due ||
                        configuration_count != 1 || (!VERIFY_IMAGE && first_outputs != 0) ||
                        u_testbed.u_core.weights_loaded !== 1'b1 ||
                        u_testbed.in_valid !== 1'b0 ||
                        u_testbed.out_data1 !== expected_output_data ||
                        u_testbed.out_addr1 !== (VERIFY_IMAGE ? first_outputs : 0) ||
                        u_testbed.out_data2 !== captured_config[7:0])
                        $fatal(1, "Public first output timing, count, data or address failed");
                    first_outputs = first_outputs + 1;
                    held_output_data = u_testbed.out_data1;
                    held_output_addr = u_testbed.out_addr1;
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
        if (VERIFY_IMAGE) begin
            wait (u_testbed.exe_finish === 1'b1);
            #3;
            $fatal(1, "Image finish was not validated by the monitor");
        end
        if (VERIFY_FIRST)
            verify_public_first_point;
        if (configuration_count != 1 || u_testbed.protocol_errors != 0)
            $fatal(1, "Public configuration count or protocol check failed");
        if (VERIFY_OUTPUT)
            $display("PASS: public first-output prefix, K=%0d W=%0d, one port-1 write at address zero, next-edge timing and independent result; later points not checked",
                     captured_config[15:8], captured_config[7:0]);
        else if (VERIFY_FIRST)
            $display("PASS: public first-point pipeline, K=%0d W=%0d, real configuration/weight input, one start/result, independent sum and intact image",
                     captured_config[15:8], captured_config[7:0]);
        else
            $display("PASS: public configuration only, K=%0d W=%0d, one-cycle valid, scan drained, finish=0",
                     captured_config[15:8], captured_config[7:0]);
        $finish;
    end

    initial begin
        #(VERIFY_IMAGE ? 2400000 : 100000);
        $fatal(1, "Timeout waiting for public configuration validation");
    end
endmodule

module public_first_point_tb;
    public_config_tb #(.VERIFY_FIRST(1)) u_test ();
endmodule

module public_first_output_tb;
    public_config_tb #(.VERIFY_FIRST(1), .VERIFY_OUTPUT(1)) u_test ();
endmodule

module public_image_walk_tb;
    public_config_tb #(.VERIFY_FIRST(1), .VERIFY_OUTPUT(1), .VERIFY_IMAGE(1)) u_test ();
endmodule

module streaming_reader_tb;
    reg clk = 1'b0;
    reg rst_n = 1'b1;
    reg request_valid = 1'b0;
    reg inside_image = 1'b0;
    reg [11:0] source_addr = 12'd0;
    wire request_ready, sram_cen, sram_wen, pixel_valid;
    wire [11:0] sram_addr;
    wire [7:0] sram_q, pixel_data;
    reg [2:0] expected_valid = 3'd0;
    reg [7:0] expected_data [0:2];
    reg expected_inside = 1'b0;
    reg [11:0] expected_addr = 12'd0;
    integer accepted = 0;
    integer returned = 0;
    integer cancelled = 0;
    integer memory_index;
    integer request_index;

    source_pixel_reader u_reader (
        .i_clk(clk), .i_rst_n(rst_n), .i_request_valid(request_valid),
        .i_inside_image(inside_image), .i_source_addr(source_addr), .i_sram_q(sram_q),
        .o_request_ready(request_ready), .o_sram_cen(sram_cen), .o_sram_wen(sram_wen),
        .o_sram_addr(sram_addr), .o_pixel_valid(pixel_valid), .o_pixel_data(pixel_data)
    );

    sram_4096x8 u_sram (
        .CLK(clk), .CEN(sram_cen), .WEN(sram_wen), .A(sram_addr),
        .D(8'd0), .Q(sram_q)
    );

    always #2.6 clk = !clk;

    always @(posedge clk) begin
        if (rst_n) begin
            if (request_ready !== 1'b1 || sram_wen !== 1'b1 ||
                sram_cen !== !(expected_valid[0] && expected_inside))
                $fatal(1, "Streaming reader ready/CEN/WEN mismatch");
            if (!sram_cen && sram_addr !== expected_addr)
                $fatal(1, "SRAM read address must match the previous accepted request");
            expected_data[2] = expected_data[1];
            expected_data[1] = expected_data[0];
            expected_data[0] = inside_image ? (source_addr * 37 + 11) % 256 : 0;
            expected_valid = {expected_valid[1:0], request_valid};
            expected_inside = inside_image;
            expected_addr = source_addr;
            if (request_valid)
                accepted = accepted + 1;
            #0.1;
            if (pixel_valid !== expected_valid[2])
                $fatal(1, "Reader valid latency/bubble mismatch");
            if (expected_valid[2]) begin
                if (pixel_data !== expected_data[2])
                    $fatal(1, "Reader data/order/padding mismatch: got=%0d expected=%0d", pixel_data, expected_data[2]);
                returned = returned + 1;
            end
        end
    end

    task drive_request;
        input valid_value;
        input inside_value;
        input [11:0] address_value;
        begin
            @(negedge clk);
            request_valid = valid_value;
            inside_image = inside_value;
            source_addr = address_value;
        end
    endtask

    task flush_reset;
        begin
            @(negedge clk);
            cancelled = cancelled + accepted - returned - cancelled;
            rst_n = 1'b0;
            request_valid = 1'b0;
            expected_valid = 3'd0;
            #0.1;
            if (request_ready !== 1'b0 || sram_cen !== 1'b1 || pixel_valid !== 1'b0)
                $fatal(1, "Reader asynchronous reset did not flush/disable requests");
            repeat (2) @(negedge clk);
            rst_n = 1'b1;
        end
    endtask

    initial begin
        for (memory_index = 0; memory_index < 4096; memory_index = memory_index + 1)
            u_sram.mem[memory_index] = (memory_index * 37 + 11) % 256;
        rst_n = 1'b0;
        flush_reset;
        for (request_index = 0; request_index < 32; request_index = request_index + 1)
            drive_request(1'b1, 1'b1, request_index);
        for (request_index = 0; request_index < 120; request_index = request_index + 1)
            drive_request(request_index % 5 != 0, request_index % 3 != 0,
                          (request_index * 97 + 4093) % 4096);
        drive_request(1'b0, 1'b0, 12'd0);
        repeat (4) @(negedge clk);
        if (accepted != returned)
            $fatal(1, "Reader lost requests before reset");
        drive_request(1'b1, 1'b1, 12'd4095);
        drive_request(1'b1, 1'b0, 12'd17);
        flush_reset;
        drive_request(1'b0, 1'b0, 12'd0);
        repeat (4) @(negedge clk);
        for (request_index = 0; request_index < 32; request_index = request_index + 1)
            drive_request(1'b1, request_index % 2 == 0, 4095 - request_index);
        drive_request(1'b0, 1'b0, 12'd0);
        repeat (4) @(negedge clk);
        if (accepted != returned + cancelled || cancelled != 2)
            $fatal(1, "Reader request/response/reset cancellation count mismatch");
        $display("PASS: streaming reader %0d accepted, %0d returned, %0d reset-cancelled; II=1 bursts, address jumps, bubbles, padding, pipeline drain", accepted, returned, cancelled);
        $finish;
    end

    initial begin
        #10000;
        $fatal(1, "Streaming reader watchdog");
    end
endmodule

module integrated_reset_tb;
    parameter STRESS_ARITHMETIC = 0;
    reg clk = 1'b0;
    reg rst_n = 1'b1;
    reg in_valid = 1'b0;
    reg [31:0] in_data = 32'd0;
    wire in_ready;
    wire [7:0] out_data1, out_data2, out_data3, out_data4;
    wire [11:0] out_addr1, out_addr2, out_addr3, out_addr4;
    wire out_valid1, out_valid2, out_valid3, out_valid4;
    wire exe_finish;
    reg [7:0] image_mem [0:4095];
    reg [7:0] weight_mem [0:24];
    reg [7:0] golden_mem [0:4095];
    reg [7:0] reset_snapshot [0:4095];
    reg image_present = 1'b0;
    reg result_due = 1'b0;
    reg finalize_due = 1'b0;
    reg last_term_due = 1'b0;
    reg product_capture_due = 1'b0;
    reg signed [15:0] expected_product [0:3];
    reg signed [20:0] expected_sum [0:3];
    integer issued_terms = 0;
    integer pixel_terms = 0;
    integer consumed_terms = 0;
    integer reference_row;
    integer reference_col;
    integer reference_pixel;
    integer reference_sum [0:3];
    integer mac_input_terms = 0;
    integer mac_first_cycle = 0;
    integer monitor_lane;
    integer output_lane;
    integer reset_lane;
    integer captured_slot;
    reg tile_capture_due;
    reg [7:0] captured_value;
    reg [4095:0] seen_addresses = 4096'd0;
    wire [7:0] output_data [0:3];
    wire [11:0] output_addr [0:3];
    integer prefetch_overlaps = 0;
    integer overlapping_cycles = 0;
    integer point_first_cycle = 0;
    integer monitor_cycle = 0;
    integer expected_weight;
    integer selected_k = 0;
    integer selected_w = 0;
    integer configuration_count = 0;
    integer start_count = 0;
    integer result_count = 0;
    integer output_count = 0;
    integer weight_words = 0;
    integer scenario;
    integer interrupt_phase;
    integer hold_cycle;
    integer recovered_images = 0;

    core u_core (
        .i_clk(clk), .i_rst_n(rst_n), .i_in_valid(in_valid), .i_in_data(in_data),
        .o_in_ready(in_ready),
        .o_out_data1(out_data1), .o_out_data2(out_data2),
        .o_out_data3(out_data3), .o_out_data4(out_data4),
        .o_out_addr1(out_addr1), .o_out_addr2(out_addr2),
        .o_out_addr3(out_addr3), .o_out_addr4(out_addr4),
        .o_out_valid1(out_valid1), .o_out_valid2(out_valid2),
        .o_out_valid3(out_valid3), .o_out_valid4(out_valid4),
        .o_exe_finish(exe_finish)
    );

    always #2.5 clk = !clk;

    assign output_data[0] = out_data1;
    assign output_data[1] = out_data2;
    assign output_data[2] = out_data3;
    assign output_data[3] = out_data4;
    assign output_addr[0] = out_addr1;
    assign output_addr[1] = out_addr2;
    assign output_addr[2] = out_addr3;
    assign output_addr[3] = out_addr4;

    function integer source_reference;
        input integer output_index;
        input integer tap_index;
        integer source_row;
        integer source_col;
        begin
            source_row = output_index / 64 + tap_index / selected_k - (selected_k - 1) / 2;
            source_col = output_index % 64 + tap_index % selected_k - (selected_k - 1) / 2;
            source_reference = 0;
            if (source_row >= 0 && source_row < 64 && source_col >= 0 && source_col < 64)
                source_reference = image_mem[source_row * 64 + source_col];
        end
    endfunction

    function integer weight_reference;
        input integer tap_index;
        integer decoded_weight;
        begin
            decoded_weight = weight_mem[tap_index];
            if (selected_w == 4)
                decoded_weight = (decoded_weight / 16) * 16;
            if (decoded_weight >= 128)
                decoded_weight = decoded_weight - 256;
            weight_reference = decoded_weight;
        end
    endfunction

    always @(posedge clk) begin
        if (rst_n) begin
            monitor_cycle = monitor_cycle + 1;
            result_due = u_core.mac_result_valid;
            finalize_due = u_core.mac_finalize_pending;
            last_term_due = u_core.mac_busy && !finalize_due &&
                            u_core.mac_product_valid &&
                            u_core.mac_term_index == u_core.weight_total - 1;
            product_capture_due = u_core.mac_pixel_valid &&
                                  u_core.mac_busy && !finalize_due;
            tile_capture_due = u_core.tap_pixel_valid && u_core.mac_busy && !u_core.tile_ready;
            for (monitor_lane = 0; monitor_lane < 4; monitor_lane = monitor_lane + 1)
                expected_sum[monitor_lane] = u_core.lane_sum[monitor_lane];
            if (u_core.mac_start) begin
                issued_terms = 0;
                pixel_terms = 0;
                consumed_terms = 0;
                mac_input_terms = 0;
                for (monitor_lane = 0; monitor_lane < 4; monitor_lane = monitor_lane + 1) begin
                    reference_sum[monitor_lane] = 0;
                    expected_sum[monitor_lane] = 21'sd0;
                end
            end
            if (u_core.tap_request_valid && u_core.tap_request_ready) begin
                if (issued_terms == 0)
                    point_first_cycle = monitor_cycle;
                if (issued_terms >= selected_k * (selected_k + 3) ||
                    u_core.tile_issue_count !== issued_terms ||
                    monitor_cycle != point_first_cycle + issued_terms)
                    $fatal(1, "Tile requests must be ordered with II=1");
                reference_row = output_count / 64 + issued_terms / (selected_k + 3) - (selected_k - 1) / 2;
                reference_col = output_count % 64 + issued_terms % (selected_k + 3) - (selected_k - 1) / 2;
                if (u_core.tap_location[12] !==
                    (reference_row >= 0 && reference_row < 64 && reference_col >= 0 && reference_col < 64))
                    $fatal(1, "Issue padding mismatch");
                if (u_core.tap_location[12] &&
                    u_core.tap_location[11:0] !== reference_row * 64 + reference_col)
                    $fatal(1, "Issue address mismatch");
                issued_terms = issued_terms + 1;
            end
            if (tile_capture_due) begin
                if (pixel_terms >= issued_terms)
                    $fatal(1, "Pixel without an accepted request");
                reference_row = output_count / 64 + pixel_terms / (selected_k + 3) - (selected_k - 1) / 2;
                reference_col = output_count % 64 + pixel_terms % (selected_k + 3) - (selected_k - 1) / 2;
                reference_pixel = 0;
                if (reference_row >= 0 && reference_row < 64 && reference_col >= 0 && reference_col < 64)
                    reference_pixel = image_mem[reference_row * 64 + reference_col];
                if (u_core.tap_pixel_data !== reference_pixel ||
                    u_core.tile_capture_count !== pixel_terms ||
                    u_core.tile_write_row !== pixel_terms / (selected_k + 3) ||
                    u_core.tile_write_col !== pixel_terms % (selected_k + 3))
                    $fatal(1, "Tile pixel/write-order mismatch at slot %0d", pixel_terms);
                captured_slot = pixel_terms / (selected_k + 3) * 8 + pixel_terms % (selected_k + 3);
                captured_value = reference_pixel;
                pixel_terms = pixel_terms + 1;
            end
            if (product_capture_due) begin
                if (mac_input_terms == 0)
                    mac_first_cycle = monitor_cycle;
                if (!u_core.tile_ready || pixel_terms != selected_k * (selected_k + 3) ||
                    u_core.mac_issue_index !== mac_input_terms ||
                    monitor_cycle != mac_first_cycle + mac_input_terms ||
                    u_core.tap_pixel_weight !== weight_mem[mac_input_terms] ||
                    u_core.tap_pixel_last !== (mac_input_terms == selected_k * selected_k - 1))
                    $fatal(1, "Four-lane issue/weight/last mismatch");
                for (monitor_lane = 0; monitor_lane < 4; monitor_lane = monitor_lane + 1) begin
                    expected_product[monitor_lane] = source_reference(output_count + monitor_lane, mac_input_terms) * weight_reference(mac_input_terms);
                    if (u_core.lane_product[monitor_lane] !== expected_product[monitor_lane])
                        $fatal(1, "Lane input mismatch lane=%0d tap=%0d", monitor_lane, mac_input_terms);
                end
                mac_input_terms = mac_input_terms + 1;
            end
            if (u_core.mac_product_valid) begin
                if (consumed_terms >= mac_input_terms ||
                    u_core.mac_term_index !== consumed_terms ||
                    u_core.mac_product_last !== (consumed_terms == selected_k * selected_k - 1))
                    $fatal(1, "Consumed product/last/order mismatch at tap %0d", consumed_terms);
                for (monitor_lane = 0; monitor_lane < 4; monitor_lane = monitor_lane + 1) begin
                    reference_pixel = source_reference(output_count + monitor_lane, consumed_terms);
                    expected_weight = weight_reference(consumed_terms);
                    if ($signed(u_core.lane_product_reg[monitor_lane]) !== reference_pixel * expected_weight)
                        $fatal(1, "Registered product mismatch lane=%0d tap=%0d", monitor_lane, consumed_terms);
                    reference_sum[monitor_lane] = reference_sum[monitor_lane] + reference_pixel * expected_weight;
                    expected_sum[monitor_lane] = reference_sum[monitor_lane];
                end
                consumed_terms = consumed_terms + 1;
            end
            if (u_core.mac_pixel_valid && u_core.mac_product_valid)
                overlapping_cycles = overlapping_cycles + 1;
            if (u_core.tap_request_valid && u_core.tap_pixel_valid)
                prefetch_overlaps = prefetch_overlaps + 1;
            if (finalize_due && (issued_terms != selected_k * (selected_k + 3) ||
                                 pixel_terms != issued_terms ||
                                 consumed_terms != selected_k * selected_k ||
                                 mac_input_terms != consumed_terms || u_core.tap_pending !== 1'b0))
                $fatal(1, "Finalization before pipeline drain");
            if (finalize_due && (u_core.tap_request_valid !== 1'b0 ||
                                 u_core.mac_busy !== 1'b1))
                $fatal(1, "Finalization must block tap requests and remain busy");
            if (in_valid && in_ready && u_core.image_loaded)
                weight_words = weight_words + 1;
            if (u_core.mac_start) begin
                if (configuration_count != 1 || !u_core.weights_loaded ||
                    u_core.point_state !== u_core.POINT_START ||
                    u_core.mac_busy !== 1'b0 || start_count * 4 != output_count ||
                    u_core.mac_output_row !== output_count / 64 ||
                    u_core.mac_output_col !== output_count % 64)
                    $fatal(1, "Reset recovery start/coordinate failed, scenario=%0d", scenario);
                start_count = start_count + 1;
            end
            #0.25;
            if (u_core.mac_product_valid !== product_capture_due)
                $fatal(1, "Product valid must follow the accepted pixel by one stage");
            if (tile_capture_due && u_core.tile_mem[captured_slot] !== captured_value)
                $fatal(1, "Tile buffer stored the wrong pixel");
            for (monitor_lane = 0; monitor_lane < 4; monitor_lane = monitor_lane + 1) begin
                if (product_capture_due && u_core.lane_product_reg[monitor_lane] !== expected_product[monitor_lane])
                    $fatal(1, "Product register mismatch lane=%0d", monitor_lane);
                if (u_core.mac_busy && !u_core.mac_start && u_core.lane_sum[monitor_lane] !== expected_sum[monitor_lane])
                    $fatal(1, "Accumulator mismatch lane=%0d", monitor_lane);
            end
            if (last_term_due && (u_core.mac_finalize_pending !== 1'b1 ||
                                  u_core.mac_result_valid !== 1'b0 ||
                                  u_core.mac_busy !== 1'b1))
                $fatal(1, "Last tap must defer the result by one cycle");
            if (finalize_due && (u_core.mac_finalize_pending !== 1'b0 ||
                                 u_core.mac_result_valid !== 1'b1 ||
                                 u_core.mac_busy !== 1'b0))
                $fatal(1, "Finalization must publish exactly on the next cycle");
            if (u_core.mac_result_valid)
                result_count = result_count + 1;
            if (u_core.weights_loaded && configuration_count == 1 &&
                out_valid1 !== result_due)
                $fatal(1, "Reset recovery stale/missing result pulse");
            if (exe_finish && (output_count != 4096 || start_count != 1024 ||
                               result_count != 1024 || seen_addresses !== {4096{1'b1}}))
                $fatal(1, "Reset recovery finish before complete new image");
        end
    end

    always @(negedge clk) begin
        #0.1;
        if (rst_n) begin
            if (in_valid && {out_valid4, out_valid3, out_valid2, out_valid1} !== 4'b0000)
                $fatal(1, "Reset recovery input/output overlap");
            case ({out_valid4, out_valid3, out_valid2, out_valid1})
                4'b0000: begin end
                4'b0011: begin
                    if (configuration_count != 0 || out_data1 !== selected_k ||
                        out_data2 !== selected_w || out_data3 !== 8'd0 ||
                        out_data4 !== 8'd0)
                        $fatal(1, "Reset recovery configuration mismatch or duplicate");
                    configuration_count = configuration_count + 1;
                end
                4'b1111: begin
                    if (configuration_count != 1 || output_count >= 4096 ||
                        result_count * 4 != output_count + 4 ||
                        start_count * 4 != output_count + 4)
                        $fatal(1, "Four-output group count mismatch");
                    for (output_lane = 0; output_lane < 4; output_lane = output_lane + 1) begin
                        if (output_addr[output_lane] !== output_count + output_lane ||
                            output_data[output_lane] !== golden_mem[output_count + output_lane] ||
                            seen_addresses[output_addr[output_lane]] !== 1'b0)
                            $fatal(1, "Four-port golden/address/duplicate mismatch scenario=%0d lane=%0d addr=%0d",
                                   scenario, output_lane, output_count + output_lane);
                        seen_addresses[output_addr[output_lane]] = 1'b1;
                    end
                    output_count = output_count + 4;
                end
                default: $fatal(1, "Reset recovery invalid/unknown output valids");
            endcase
        end
    end

    task reset_and_check;
        integer image_index;
        begin
            if (image_present)
                for (image_index = 0; image_index < 4096; image_index = image_index + 1)
                    reset_snapshot[image_index] = u_core.u_image_sram.mem[image_index];
            rst_n = 1'b0;
            in_valid = 1'b0;
            in_data = 32'd0;
            configuration_count = 0;
            start_count = 0;
            result_count = 0;
            output_count = 0;
            weight_words = 0;
            issued_terms = 0;
            pixel_terms = 0;
            consumed_terms = 0;
            mac_input_terms = 0;
            seen_addresses = 4096'd0;
            for (reset_lane = 0; reset_lane < 4; reset_lane = reset_lane + 1)
                reference_sum[reset_lane] = 0;
            result_due = 1'b0;
            #0.25;
            if (u_core.point_state !== u_core.POINT_WAIT ||
                {u_core.mac_output_row, u_core.mac_output_col} !== 12'd0 ||
                u_core.mac_busy !== 1'b0 || u_core.tap_pending !== 1'b0 ||
                u_core.mac_finalize_pending !== 1'b0 ||
                u_core.mac_product_valid !== 1'b0 ||
                u_core.mac_product_last !== 1'b0 ||
                u_core.mac_result_valid !== 1'b0 || u_core.mac_term_index !== 5'd0 ||
                u_core.tile_ready !== 1'b0 || u_core.tile_issue_count !== 6'd0 ||
                u_core.tile_capture_count !== 6'd0 ||
                {u_core.tap_row, u_core.tap_col} !== 6'd0 ||
                u_core.mac_issue_index !== 5'd0 ||
                u_core.u_source_reader.read_valid !== 1'b0 ||
                u_core.u_source_reader.capture_valid !== 1'b0 ||
                u_core.tap_pixel_valid !== 1'b0 ||
                u_core.image_loaded !== 1'b0 || u_core.weights_loaded !== 1'b0 ||
                u_core.config_sent !== 1'b0 || u_core.word_pending !== 1'b0 ||
                u_core.read_pending !== 1'b0 || u_core.scan_done !== 1'b0 ||
                u_core.mac_start !== 1'b0 || u_core.tap_request_valid !== 1'b0 ||
                u_core.tap_request_ready !== 1'b0 || u_core.sram_cen !== 1'b1 ||
                u_core.sram_wen !== 1'b1 || in_ready !== 1'b0 ||
                {out_valid4, out_valid3, out_valid2, out_valid1, exe_finish} !== 5'd0 ||
                {out_data1, out_data2, out_data3, out_data4} !== 32'd0 ||
                {out_addr1, out_addr2, out_addr3, out_addr4} !== 48'd0)
                $fatal(1, "Asynchronous integrated reset failed before next clock edge");
            for (reset_lane = 0; reset_lane < 4; reset_lane = reset_lane + 1)
                if (u_core.lane_product_reg[reset_lane] !== 16'sd0 ||
                    u_core.lane_sum[reset_lane] !== 21'sd0 ||
                    u_core.lane_result[reset_lane] !== 8'd0)
                    $fatal(1, "Reset did not clear lane %0d", reset_lane);
            if (image_present)
                for (image_index = 0; image_index < 4096; image_index = image_index + 1)
                    if (u_core.u_image_sram.mem[image_index] !== reset_snapshot[image_index])
                        $fatal(1, "Reset must disable SRAM, not clear its contents");
            repeat (2) @(negedge clk);
            #0.25;
            rst_n = 1'b1;
            repeat (4) begin
                @(negedge clk);
                #0.25;
                if (u_core.mac_start !== 1'b0 || u_core.mac_busy !== 1'b0 ||
                    u_core.mac_finalize_pending !== 1'b0 ||
                    u_core.mac_product_valid !== 1'b0 ||
                    u_core.tap_pending !== 1'b0 || u_core.tap_pixel_valid !== 1'b0 ||
                    u_core.mac_result_valid !== 1'b0 ||
                    u_core.tap_request_valid !== 1'b0 || u_core.sram_cen !== 1'b1 ||
                    {out_valid4, out_valid3, out_valid2, out_valid1, exe_finish} !== 5'd0)
                    $fatal(1, "Old transaction survived reset before new input");
            end
        end
    endtask

    task send_reset_word;
        input [31:0] word_value;
        integer wait_cycles;
        begin
            @(negedge clk);
            #0.25;
            in_valid = 1'b1;
            in_data = word_value;
            wait_cycles = 0;
            @(posedge clk);
            while (in_ready !== 1'b1 && wait_cycles < 30) begin
                wait_cycles = wait_cycles + 1;
                @(posedge clk);
            end
            if (in_ready !== 1'b1)
                $fatal(1, "Reset recovery input handshake timeout");
            @(negedge clk);
            #0.25;
            in_valid = 1'b0;
            in_data = 32'd0;
        end
    endtask

    task load_reset_pattern;
        input integer pattern_number;
        integer image_index;
        integer weight_index;
        integer term_count;
        integer golden_sum;
        integer golden_value;
        begin
            selected_k = (pattern_number + 1) / 2 + 2;
            selected_w = pattern_number % 2 ? 4 : 8;
            term_count = selected_k * selected_k;
            $readmemh($sformatf("../00_TESTBED/PATTERNS/image_tb%0d.dat", pattern_number), image_mem);
            $readmemh($sformatf("../00_TESTBED/PATTERNS/weight_tb%0d.dat", pattern_number), weight_mem, 0, term_count - 1);
            $readmemh($sformatf("../00_TESTBED/PATTERNS/golden_tb%0d.dat", pattern_number), golden_mem);
            if (STRESS_ARITHMETIC) begin
                for (image_index = 0; image_index < 4096; image_index = image_index + 1)
                    image_mem[image_index] = 8'hfe | {7'd0, image_mem[image_index][0]};
                for (weight_index = 0; weight_index < term_count; weight_index = weight_index + 1) begin
                    case (pattern_number)
                        1: weight_mem[weight_index] = 8'h8f;
                        2: weight_mem[weight_index] = 8'h7f;
                        3: weight_mem[weight_index] = weight_index % 2 ? 8'h8f : 8'h7f;
                        4: weight_mem[weight_index] = weight_index % 2 ? 8'h80 : 8'h7f;
                        5: weight_mem[weight_index] = 8'h7f;
                        6: weight_mem[weight_index] = 8'h80;
                    endcase
                end
                for (image_index = 0; image_index < 4096; image_index = image_index + 1) begin
                    golden_sum = 0;
                    for (weight_index = 0; weight_index < term_count; weight_index = weight_index + 1)
                        golden_sum = golden_sum + source_reference(image_index, weight_index) * weight_reference(weight_index);
                    golden_value = golden_sum > 0 ? (golden_sum + 64) / 128 : 0;
                    golden_mem[image_index] = golden_value > 255 ? 255 : golden_value;
                end
            end
            for (image_index = 0; image_index < 4096; image_index = image_index + 4)
                send_reset_word({image_mem[image_index], image_mem[image_index + 1],
                                 image_mem[image_index + 2], image_mem[image_index + 3]});
            wait (configuration_count == 1);
            for (weight_index = 0; weight_index < term_count; weight_index = weight_index + 4)
                send_reset_word({weight_mem[weight_index],
                                 weight_index + 1 < term_count ? weight_mem[weight_index + 1] : 8'd0,
                                 weight_index + 2 < term_count ? weight_mem[weight_index + 2] : 8'd0,
                                 weight_index + 3 < term_count ? weight_mem[weight_index + 3] : 8'd0});
            wait (u_core.weights_loaded === 1'b1);
            #0.25;
            if (weight_words != (term_count + 3) / 4 || u_core.weight_count !== term_count)
                $fatal(1, "Reset recovery weight handshake count failed");
            for (weight_index = 0; weight_index < term_count; weight_index = weight_index + 1)
                if (u_core.weight_mem[weight_index] !== weight_mem[weight_index])
                    $fatal(1, "Reset recovery stale weight at index %0d", weight_index);
            for (image_index = 0; image_index < 4096; image_index = image_index + 1)
                if (u_core.u_image_sram.mem[image_index] !== image_mem[image_index])
                    $fatal(1, "Reset recovery image reload failed at %0d", image_index);
            image_present = 1'b1;
        end
    endtask

    task wait_for_interrupt;
        input integer phase;
        integer wait_cycles;
        reg reached;
        begin
            reached = 1'b0;
            wait_cycles = 0;
            while (!reached && wait_cycles < 6000) begin
                @(posedge clk);
                #0.5;
                wait_cycles = wait_cycles + 1;
                case (phase)
                    0: reached = output_count >= 1 && u_core.tap_pending === 1'b1 &&
                                 u_core.u_source_reader.read_valid === 1'b1 &&
                                 u_core.u_source_reader.capture_valid === 1'b1;
                    1: reached = u_core.mac_busy === 1'b1 && u_core.lane_sum[0] != 0 &&
                                 u_core.mac_term_index > 0 &&
                                 u_core.mac_term_index < u_core.weight_total - 1;
                    2: reached = output_count >= 1 &&
                                 u_core.point_state === u_core.POINT_START &&
                                 u_core.mac_busy === 1'b0 && u_core.mac_start === 1'b1;
                    3: reached = u_core.mac_finalize_pending === 1'b1;
                    4: reached = u_core.mac_product_valid === 1'b1;
                    5: reached = u_core.tile_ready === 1'b1 && u_core.mac_issue_index == 0;
                    default: $fatal(1, "Unknown reset interruption phase");
                endcase
            end
            if (!reached)
                $fatal(1, "Reset interruption coverage timeout, phase=%0d scan_done=%b starts=%0d outputs=%0d",
                       phase, u_core.scan_done, start_count, output_count);
            $display("CHECK: interrupt tb%0d phase=%0d output=%0d index=%0d sum=%0d at %0t",
                     scenario, phase, output_count, u_core.mac_term_index, u_core.lane_sum[0], $time);
        end
    endtask

    task verify_recovered_image;
        integer image_index;
        reg [7:0] held_data;
        begin
            wait (exe_finish === 1'b1);
            #0.5;
            if (configuration_count != 1 || start_count != 1024 ||
                result_count != 1024 || output_count != 4096 || seen_addresses !== {4096{1'b1}})
                $fatal(1, "Recovered image incomplete");
            held_data = out_data1;
            for (image_index = 0; image_index < 4096; image_index = image_index + 1)
                if (u_core.u_image_sram.mem[image_index] !== image_mem[image_index])
                    $fatal(1, "Recovered convolution modified image SRAM");
            for (hold_cycle = 0; hold_cycle < 20; hold_cycle = hold_cycle + 1) begin
                @(negedge clk);
                #0.5;
                if (exe_finish !== 1'b1 || u_core.point_state !== u_core.POINT_DONE ||
                    u_core.mac_finalize_pending !== 1'b0 ||
                    u_core.mac_product_valid !== 1'b0 ||
                    u_core.mac_busy !== 1'b0 || u_core.tap_pending !== 1'b0 ||
                    u_core.mac_start !== 1'b0 || u_core.tap_request_valid !== 1'b0 ||
                    u_core.sram_cen !== 1'b1 || in_ready !== 1'b0 ||
                    {out_valid4, out_valid3, out_valid2, out_valid1} !== 4'd0 ||
                    out_addr1 !== 12'd4092 || out_data1 !== held_data ||
                    start_count != 1024 || result_count != 1024 || output_count != 4096)
                    $fatal(1, "DONE must hold finish/data and remain idle after reset recovery");
            end
            recovered_images = recovered_images + 1;
            $display("PASS: reset tb%0d -> tb%0d, phase=%0d, 4096 ordered golden outputs and 20 DONE idle cycles",
                     scenario, 7 - scenario, interrupt_phase);
        end
    endtask

    initial begin
        #0.5;
        for (scenario = 1; scenario <= 6; scenario = scenario + 1) begin
            reset_and_check;
            load_reset_pattern(scenario);
            interrupt_phase = (scenario - 1) % 6;
            wait_for_interrupt(interrupt_phase);
            reset_and_check;
            load_reset_pattern(7 - scenario);
            verify_recovered_image;
        end
        if (recovered_images != 6)
            $fatal(1, "Reset recovery did not cover all six modes");
        if (overlapping_cycles == 0 || prefetch_overlaps == 0)
            $fatal(1, "No overlapped reader or MAC pipeline activity observed");
        $display("PASS: four-lane pixel/weight/last/product/sum checks, stress=%0d, II=1 tile and MAC issues, %0d MAC and %0d prefetch overlapping cycles", STRESS_ARITHMETIC, overlapping_cycles, prefetch_overlaps);
        $display("PASS: integrated asynchronous reset, six mode-changing reloads, tile-read/partial-sum/group-boundary/finalization/product/tile-ready interruptions, 24576 four-port golden outputs, no duplicate/missing address, no internal force");
        $finish;
    end

    initial begin
        #12000000;
        $fatal(1, "Integrated reset/recovery watchdog");
    end
endmodule