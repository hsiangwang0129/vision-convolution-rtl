`timescale 1ns/1ps


module loader_tb;
    reg rst_n;
    reg clk;
    wire in_ready;
    wire [7:0] out_data1, out_data2, out_data3, out_data4;
    wire [11:0] out_addr1, out_addr2, out_addr3, out_addr4;
    wire out_valid1, out_valid2, out_valid3, out_valid4;
    wire exe_finish;
    reg in_valid;
    reg [31:0] in_data;
    integer byte_idx;
    integer word_idx;
    reg [31:0] expected_word;
    integer read_request_count;
    integer pixel_count;
    reg expected_pixel_valid;
    reg [11:0] expected_pixel_addr;
    reg sampled_pixel_valid;
    reg [11:0] sampled_pixel_addr;

    function [7:0] expected_pixel;
        input [11:0] address;
        integer expected_word_idx;
        reg [31:0] pixel_word;
        begin
            expected_word_idx = address >> 2;
            case (expected_word_idx)
                0: pixel_word = 32'h12345678;
                1: pixel_word = 32'h9ABCDEF0;
                2: pixel_word = 32'h11223344;
                default: pixel_word = {expected_word_idx[7:0], 8'h5A,
                                      ~expected_word_idx[7:0], 8'hA5};
            endcase
            expected_pixel = pixel_word >> (24 - 8 * address[1:0]);
        end
    endfunction


    core u_core (
        .i_clk      (clk),
        .i_rst_n    (rst_n),
        .i_in_valid (in_valid),
        .i_in_data  (in_data),
        .o_in_ready (in_ready),
        .o_out_data1 (out_data1),
        .o_out_data2 (out_data2),
        .o_out_data3 (out_data3),
        .o_out_data4 (out_data4),
        .o_out_addr1 (out_addr1),
        .o_out_addr2 (out_addr2),
        .o_out_addr3 (out_addr3),
        .o_out_addr4 (out_addr4),
        .o_out_valid1 (out_valid1),
        .o_out_valid2 (out_valid2),
        .o_out_valid3 (out_valid3),
        .o_out_valid4 (out_valid4),
        .o_exe_finish (exe_finish)
    );
    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end
    initial begin
        rst_n = 1'b1;
        #2 rst_n = 1'b0;
        #10 rst_n = 1'b1;
    end

    initial begin
        $timeformat(-9, 0, " ns", 0);
        $monitor("time=%0t clk=%b rst_n=%b in_ready=%b",
         $time, clk, rst_n, in_ready);
    end

    initial begin
        #100000;
        $fatal(1, "Loader test timed out");
    end

    initial begin
        read_request_count = 0;
        pixel_count = 0;
        expected_pixel_valid = 1'b0;
        expected_pixel_addr = 12'd0;
        wait (rst_n === 1'b0);
        wait (rst_n === 1'b1);
        forever begin
            @(posedge clk);
            sampled_pixel_valid = expected_pixel_valid;
            sampled_pixel_addr = expected_pixel_addr;
            expected_pixel_valid = (u_core.image_loaded === 1'b1) &&
                                   (read_request_count < 4096);
            if (expected_pixel_valid) begin
                expected_pixel_addr = read_request_count;
                read_request_count = read_request_count + 1;
            end

            #2;
            if (u_core.pixel_valid !== sampled_pixel_valid)
                $fatal(1, "Pixel valid timing incorrect at %0t", $time);
            if (sampled_pixel_valid) begin
                if (u_core.pixel_addr !== sampled_pixel_addr ||
                    u_core.pixel_addr !== pixel_count)
                    $fatal(1, "Pixel stream address incorrect: expected %0d, got %0d",
                           pixel_count, u_core.pixel_addr);
                if (u_core.pixel_lsb !== (expected_pixel(sampled_pixel_addr) & 8'h01))
                    $fatal(1, "Pixel %0d: LSB incorrect", pixel_count);
                pixel_count = pixel_count + 1;
            end
        end
    end

    initial begin
        in_valid = 1'b0;
        in_data = 32'b0;

        #3;
        if (in_ready !== 1'b0)
            $fatal(1, "At 3 ns: ready must be zero during reset");
        if ({out_data1, out_data2, out_data3, out_data4} !== 32'b0)
            $fatal(1, "At 3 ns: data ports must all be zero");
        if ({out_addr1, out_addr2, out_addr3, out_addr4} !== 48'b0)
            $fatal(1, "At 3 ns: address ports must all be zero");
        if ({out_valid1, out_valid2, out_valid3, out_valid4} !== 4'b0)
            $fatal(1, "At 3 ns: valid ports must all be zero");
        if (exe_finish !== 1'b0)
            $fatal(1, "At 3 ns: finish must be zero");
        if ({u_core.pixel_valid, u_core.pixel_addr, u_core.pixel_lsb} !== 14'b0)
            $fatal(1, "At 3 ns: pixel stream must be zero during reset");
        $display("PASS: all outputs are zero during reset");

        #10;
        if (in_ready !== 1'b0)
            $fatal(1, "At 13 ns: ready changed before posedge");
        if ({out_data1, out_data2, out_data3, out_data4} !== 32'b0)
            $fatal(1, "At 13 ns: idle data must be zero");
        if ({out_addr1, out_addr2, out_addr3, out_addr4} !== 48'b0)
            $fatal(1, "At 13 ns: idle addresses must be zero");
        if ({out_valid1, out_valid2, out_valid3, out_valid4} !== 4'b0)
            $fatal(1, "At 13 ns: unexpected output valid");
        if (exe_finish !== 1'b0)
            $fatal(1, "At 13 ns: unexpected finish");
        $display("PASS: outputs hold zero after reset release");

        #3;
        if (in_ready !== 1'b1)
            $fatal(1, "At 16 ns: ready must be one");
        if ({out_data1, out_data2, out_data3, out_data4} !== 32'b0)
            $fatal(1, "At 16 ns: idle data must be zero");
        if ({out_addr1, out_addr2, out_addr3, out_addr4} !== 48'b0)
            $fatal(1, "At 16 ns: idle addresses must be zero");
        if ({out_valid1, out_valid2, out_valid3, out_valid4} !== 4'b0)
            $fatal(1, "At 16 ns: unexpected output valid");
        if (exe_finish !== 1'b0)
            $fatal(1, "At 16 ns: unexpected finish");
        $display("PASS: ready is high and other outputs remain idle");

        @(negedge clk);
        in_valid = 1'b1;
        in_data = 32'h12345678;

        @(posedge clk);
        if (in_ready !== 1'b1)
            $fatal(1, "Core was not ready at the acceptance edge");

        #1;
        if (in_ready !== 1'b0)
            $fatal(1, "Ready must go low after accepting a word");
        if (u_core.word_buf !== 32'h12345678)
            $fatal(1, "Captured word incorrect: %h", u_core.word_buf);

        if (u_core.word_pending !== 1'b1)
            $fatal(1, "Pending flag must be set after acceptance");

        $display("PASS: input word captured and marked pending");

        @(negedge clk);
        in_valid = 1'b0;
        in_data = 32'b0;

        expected_word = 32'h12345678;

        for (byte_idx = 0; byte_idx < 4; byte_idx = byte_idx + 1) begin
            @(posedge clk);

            if (u_core.u_image_sram.CEN !== 1'b0 ||
                u_core.u_image_sram.WEN !== 1'b0)
                $fatal(1, "Byte %0d: SRAM must be writing", byte_idx);

            if (u_core.u_image_sram.A !== byte_idx)
                $fatal(1, "Byte %0d: incorrect SRAM address", byte_idx);

            if (u_core.u_image_sram.D !== expected_word[31:24])
                $fatal(1, "Byte %0d: incorrect SRAM data", byte_idx);

            $display("PASS: write address %0d, data %h",
                    byte_idx, u_core.u_image_sram.D);

            expected_word = expected_word << 8;
        end

        #1;
        if (in_ready !== 1'b1)
            $fatal(1, "Ready must recover after four writes");
        if (u_core.word_pending !== 1'b0)
            $fatal(1, "Pending must clear after four writes");

        $display("PASS: four write requests completed");

        expected_word = 32'h12345678;

        for (byte_idx = 0; byte_idx < 4; byte_idx = byte_idx + 1) begin
            if (u_core.u_image_sram.mem[byte_idx] !== expected_word[31:24])
                $fatal(1, "Memory address %0d: expected %h, got %h",
                    byte_idx, expected_word[31:24],
                    u_core.u_image_sram.mem[byte_idx]);

            $display("PASS: memory address %0d contains %h",
                    byte_idx, u_core.u_image_sram.mem[byte_idx]);

            expected_word = expected_word << 8;
        end
        
        @(negedge clk);
        in_valid = 1'b1;
        in_data = 32'h9ABCDEF0;

        @(posedge clk);
        if (in_ready !== 1'b1)
            $fatal(1, "Core must be ready for the second word");

        #1;
        if (in_ready !== 1'b0 ||
            u_core.word_buf !== 32'h9ABCDEF0)
            $fatal(1, "Second word was not captured correctly");

        @(negedge clk);
        in_valid = 1'b1;
        in_data = 32'h11223344;

        expected_word = 32'h9ABCDEF0;

        for (byte_idx = 0; byte_idx < 4; byte_idx = byte_idx + 1) begin
            @(posedge clk);

            if (in_ready !== 1'b0)
                $fatal(1, "Ready must stay low before each write completes");
            if (u_core.word_buf !== 32'h9ABCDEF0)
                $fatal(1, "Waiting input overwrote the active word");

            if (u_core.u_image_sram.CEN !== 1'b0 ||
                u_core.u_image_sram.WEN !== 1'b0)
                $fatal(1, "Second word: SRAM must be writing");

            if (u_core.u_image_sram.A !== (4 + byte_idx) ||
                u_core.u_image_sram.D !== expected_word[31:24])
                $fatal(1, "Second word: incorrect address or data");

            $display("PASS: write address %0d, data %h",
                    4 + byte_idx, u_core.u_image_sram.D);
            expected_word = expected_word << 8;
        end

        #1;
        if (in_ready !== 1'b1 || u_core.word_pending !== 1'b0)
            $fatal(1, "Second word: completion state incorrect");

        if ({u_core.u_image_sram.mem[0], u_core.u_image_sram.mem[1],
            u_core.u_image_sram.mem[2], u_core.u_image_sram.mem[3],
            u_core.u_image_sram.mem[4], u_core.u_image_sram.mem[5],
            u_core.u_image_sram.mem[6], u_core.u_image_sram.mem[7]}
            !== 64'h123456789ABCDEF0)
            $fatal(1, "Memory contents incorrect after two words");

        $display("PASS: two words stored correctly without overwriting");

        @(posedge clk);
        if (in_ready !== 1'b1)
            $fatal(1, "Core must be ready to accept the waiting word");
        if (u_core.word_buf !== 32'h9ABCDEF0)
            $fatal(1, "Waiting word was captured before the acceptance edge");

        #1;
        if (u_core.word_buf !== 32'h11223344 || in_ready !== 1'b0)
            $fatal(1, "Waiting word was not captured correctly");

        @(negedge clk);
        in_valid = 1'b0;
        in_data = 32'b0;

        repeat (4) @(posedge clk);
        #1;

        if (in_ready !== 1'b1 || u_core.word_pending !== 1'b0)
            $fatal(1, "Third word did not complete");

        if ({u_core.u_image_sram.mem[8], u_core.u_image_sram.mem[9],
             u_core.u_image_sram.mem[10], u_core.u_image_sram.mem[11]}
            !== 32'h11223344)
            $fatal(1, "Third word memory contents incorrect");

        if (u_core.write_addr !== 12'd12)
            $fatal(1, "Write pointer incorrect after three words");

        $display("PASS: waiting input accepted only after ready recovered");
        $monitoroff;

        for (word_idx = 3; word_idx < 1024; word_idx = word_idx + 1) begin
            expected_word = {word_idx[7:0], 8'h5A,
                             ~word_idx[7:0], 8'hA5};

            @(negedge clk);
            in_valid = 1'b1;
            in_data = expected_word;

            @(posedge clk);
            if (in_ready !== 1'b1)
                $fatal(1, "Word %0d: core not ready", word_idx);

            #1;
            if (in_ready !== 1'b0 ||
                u_core.word_buf !== expected_word)
                $fatal(1, "Word %0d: capture failed", word_idx);

            @(negedge clk);
            in_valid = 1'b0;
            in_data = 32'b0;

            repeat (4) @(posedge clk);
            #1;

            if ({u_core.u_image_sram.mem[word_idx * 4],
                 u_core.u_image_sram.mem[word_idx * 4 + 1],
                 u_core.u_image_sram.mem[word_idx * 4 + 2],
                 u_core.u_image_sram.mem[word_idx * 4 + 3]}
                !== expected_word)
                $fatal(1, "Word %0d: memory contents incorrect", word_idx);

            if (word_idx < 1023 && in_ready !== 1'b1)
                $fatal(1, "Word %0d: ready did not recover", word_idx);
        end

        $display("PASS: all 1024 words checked after writing at %0t", $time);
        if (in_ready !== 1'b0)
            $fatal(1, "Image full: ready must stay low");

        $display("PASS: complete image stored; input paused for processing");

        for (word_idx = 0; word_idx < 1024; word_idx = word_idx + 1) begin
            case (word_idx)
                0: expected_word = 32'h12345678;
                1: expected_word = 32'h9ABCDEF0;
                2: expected_word = 32'h11223344;
                default: expected_word = {word_idx[7:0], 8'h5A,
                                          ~word_idx[7:0], 8'hA5};
            endcase

            for (byte_idx = 0; byte_idx < 4; byte_idx = byte_idx + 1) begin
                @(posedge clk);

                if (in_ready !== 1'b0)
                    $fatal(1, "Input must remain paused during reading");

                if (u_core.u_image_sram.CEN !== 1'b0 ||
                    u_core.u_image_sram.WEN !== 1'b1)
                    $fatal(1, "SRAM must be in read mode");

                if (u_core.u_image_sram.A !== (word_idx * 4 + byte_idx))
                    $fatal(1, "Read address incorrect: expected %0d, got %0d",
                           word_idx * 4 + byte_idx, u_core.u_image_sram.A);

                #2;
                if (u_core.sram_q !== expected_word[31:24])
                    $fatal(1, "Pixel %0d: expected %h, got %h",
                           word_idx * 4 + byte_idx,
                           expected_word[31:24], u_core.sram_q);

                if (word_idx == 0 || word_idx == 1023)
                    $display("PASS: read address %0d, pixel %h",
                             word_idx * 4 + byte_idx, u_core.sram_q);
                expected_word = expected_word << 8;
            end
        end

        $display("PASS: all 4096 pixels read through SRAM Q at %0t", $time);

        repeat (3) begin
            @(posedge clk);
            #2;
            if (u_core.read_addr !== 12'd4095 ||
                u_core.u_image_sram.A !== 12'd4095)
                $fatal(1, "Read address wrapped after the final pixel");
            if (in_ready !== 1'b0 ||
                u_core.u_image_sram.CEN !== 1'b0 ||
                u_core.u_image_sram.WEN !== 1'b1)
                $fatal(1, "Read hold state incorrect after the final pixel");
            if (u_core.sram_q !== 8'hA5)
                $fatal(1, "Final pixel must remain A5, got %h", u_core.sram_q);
        end

        $display("PASS: read address holds at 4095 without wrapping");
        if (read_request_count != 4096 || pixel_count != 4096)
            $fatal(1, "Expected 4096 pixels, got %0d requests and %0d pixels",
                   read_request_count, pixel_count);
        if (u_core.pixel_valid !== 1'b0 || u_core.read_finished !== 1'b1)
            $fatal(1, "Pixel stream must stop after the final pixel");
        $display("PASS: 4096 aligned pixel LSBs; no early or repeated valid");
        $finish;
    end
endmodule

module pixel_reader_tb;
    reg clk, rst_n;
    reg request_valid, inside_image;
    reg [11:0] source_addr;
    wire request_ready;
    wire reader_cen, reader_wen;
    wire [11:0] reader_addr;
    wire pixel_valid;
    wire [7:0] pixel_data, sram_q;
    reg preload_active;
    reg [11:0] preload_addr;
    reg [7:0] preload_data;
    integer address_index;
    integer read_count;
    integer response_count;

    function [7:0] reference_pixel;
        input integer address;
        begin
            reference_pixel = (address * 37 + address / 256 + 19) % 256;
        end
    endfunction

    source_pixel_reader u_reader (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_request_valid(request_valid), .i_inside_image(inside_image),
        .i_source_addr(source_addr), .i_sram_q(sram_q),
        .o_request_ready(request_ready),
        .o_sram_cen(reader_cen), .o_sram_wen(reader_wen), .o_sram_addr(reader_addr),
        .o_pixel_valid(pixel_valid), .o_pixel_data(pixel_data)
    );

    sram_4096x8 u_sram (
        .CLK(clk),
        .CEN(preload_active ? 1'b0 : reader_cen),
        .WEN(preload_active ? 1'b0 : reader_wen),
        .A(preload_active ? preload_addr : reader_addr),
        .D(preload_data), .Q(sram_q)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    always @(posedge clk) begin
        if (!preload_active && rst_n && reader_cen === 1'b0) begin
            if (reader_wen !== 1'b1)
                $fatal(1, "READER must never write SRAM; check WEN TODO");
            read_count = read_count + 1;
        end
        #1;
        if (rst_n && pixel_valid === 1'b1)
            response_count = response_count + 1;
    end

    task check_reset;
        begin
            if ({request_ready, reader_cen, reader_wen, reader_addr,
                 pixel_valid, pixel_data} !== {1'b0, 1'b1, 1'b1, 12'd0, 1'b0, 8'd0})
                $fatal(1, "READER reset: ready=0 CEN=1 WEN=1 address/data/valid=0 required; check TODOs");
        end
    endtask

    task check_read;
        input [11:0] address;
        integer reads_before;
        integer responses_before;
        reg [7:0] expected_data;
        begin
            expected_data = reference_pixel(address);
            reads_before = read_count;
            responses_before = response_count;
            @(negedge clk);
            request_valid = 1'b1;
            inside_image = 1'b1;
            source_addr = address;
            if (request_ready !== 1'b1)
                $fatal(1, "READER idle must accept a request");
            @(posedge clk);
            #2;
            if (pixel_valid !== 1'b0 || request_ready !== 1'b0 ||
                reader_cen !== 1'b0 || reader_wen !== 1'b1 || reader_addr !== address)
                $fatal(1, "READER request address=%0d: expected latched address, busy, CEN=0 WEN=1 and no early pixel", address);

            @(negedge clk);
            source_addr = address ^ 12'hfff;
            inside_image = 1'b0;
            @(posedge clk);
            #2;
            if (pixel_valid !== 1'b0 || request_ready !== 1'b0 || reader_cen !== 1'b1 ||
                reader_addr !== address || read_count != reads_before + 1)
                $fatal(1, "READER SRAM acceptance: exactly one read, original address held, no same-edge response");

            @(negedge clk);
            request_valid = 1'b0;
            @(posedge clk);
            #2;
            if (pixel_valid !== 1'b1 || pixel_data !== expected_data ||
                request_ready !== 1'b1 || reader_cen !== 1'b1 ||
                response_count != responses_before + 1)
                $fatal(1, "READER address=%0d: expected pixel=%0d at capture edge, got valid=%b pixel=%0d",
                       address, expected_data, pixel_valid, pixel_data);

            @(posedge clk);
            #2;
            if (pixel_valid !== 1'b0 || pixel_data !== expected_data ||
                read_count != reads_before + 1 || response_count != responses_before + 1)
                $fatal(1, "READER idle gap: response must pulse once, hold data and ignore busy requests");
        end
    endtask

    task check_padding;
        integer reads_before;
        integer responses_before;
        begin
            reads_before = read_count;
            responses_before = response_count;
            @(negedge clk);
            request_valid = 1'b1;
            inside_image = 1'b0;
            source_addr = 12'd4095;
            @(posedge clk);
            #2;
            if (pixel_valid !== 1'b1 || pixel_data !== 8'd0 ||
                request_ready !== 1'b1 || reader_cen !== 1'b1 || reader_wen !== 1'b1 ||
                read_count != reads_before || response_count != responses_before + 1)
                $fatal(1, "READER padding: zero pixel, one response and no SRAM read required");
            @(negedge clk);
            request_valid = 1'b0;
            @(posedge clk);
            #2;
            if (pixel_valid !== 1'b0 || pixel_data !== 8'd0 || read_count != reads_before)
                $fatal(1, "READER padding response must not repeat in idle");
        end
    endtask

    task interrupt_read;
        input after_sram_acceptance;
        integer responses_before;
        begin
            responses_before = response_count;
            @(negedge clk);
            request_valid = 1'b1;
            inside_image = 1'b1;
            source_addr = 12'd66;
            @(posedge clk);
            #2;
            if (after_sram_acceptance) begin
                @(negedge clk);
                request_valid = 1'b0;
                @(posedge clk);
                #2;
            end
            rst_n = 1'b0;
            request_valid = 1'b0;
            #1;
            check_reset;
            repeat (2) begin
                @(posedge clk);
                #2;
                check_reset;
            end
            @(negedge clk);
            rst_n = 1'b1;
            @(posedge clk);
            #2;
            if (request_ready !== 1'b1 || pixel_valid !== 1'b0 ||
                response_count != responses_before)
                $fatal(1, "READER reset must cancel the pending response");
            check_read(12'd4095);
        end
    endtask

    initial begin
        rst_n = 1'b1;
        request_valid = 1'b0;
        inside_image = 1'b0;
        source_addr = 12'd0;
        preload_active = 1'b1;
        preload_addr = 12'd0;
        preload_data = reference_pixel(0);
        read_count = 0;
        response_count = 0;
        #1;
        rst_n = 1'b0;
        #1;
        check_reset;
        for (address_index = 0; address_index < 4096; address_index = address_index + 1) begin
            @(negedge clk);
            preload_addr = address_index[11:0];
            preload_data = reference_pixel(address_index);
            @(posedge clk);
            #2;
        end
        @(negedge clk);
        preload_active = 1'b0;
        rst_n = 1'b1;

        check_read(12'd66);
        check_padding;
        check_read(12'd0);
        check_padding;
        for (address_index = 0; address_index < 4096; address_index = address_index + 1)
            check_read(address_index[11:0]);
        $display("PASS: reader all 4096 SRAM addresses, delayed capture, busy rejection, idle gaps and padding");
        interrupt_read(1'b0);
        interrupt_read(1'b1);
        for (address_index = 0; address_index < 4096; address_index = address_index + 1)
            if (u_sram.mem[address_index] !== reference_pixel(address_index))
                $fatal(1, "READER corrupted SRAM at address %0d", address_index);
        $display("PASS: reader async reset before/after SRAM acceptance, recovery and intact memory");
        $finish;
    end

    initial begin
        #500000;
        $fatal(1, "READER test timed out");
    end
endmodule