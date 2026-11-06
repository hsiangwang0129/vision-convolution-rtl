`timescale 1ns/1ps

module test_sram;
    reg CLK;
    reg CEN;
    reg WEN;

    reg [11:0] A;
    reg [7:0] D;
    wire [7:0] Q;

    sram_4096x8 u_sram (
        .CLK(CLK),
        .CEN(CEN),
        .WEN(WEN),
        .A(A),
        .D(D),
        .Q(Q)
    );

    initial begin
        CLK = 1'b0;
        forever #5 CLK = ~CLK;
    end

    initial begin
        CEN = 1'b1;
        WEN = 1'b1;
        A = 12'b0;
        D = 8'b0;
        #10 CEN = 1'b0; WEN = 1'b0; A = 12'b0; D = 8'hA5;
        #10 WEN = 1'b1; CEN = 1'b0; A = 12'b0;
        @(posedge CLK);
        #2;
        if (Q !== 8'hA5) begin
            $fatal(1, "Test failed: expected A5, Q = %h", Q);
        end else begin
            $display("Test passed: Q = %h", Q);
        end

        @(negedge CLK);
        CEN = 1'b0;
        WEN = 1'b0;
        A = 12'd1;
        D = 8'h3C;

        @(negedge CLK);
        WEN = 1'b1;
        A = 12'd0;

        @(posedge CLK);
        #2;
        if (Q !== 8'hA5) begin
            $fatal(1, "Address 0 failed: expected A5, Q = %h", Q);
        end
        $display("Address 0 passed: Q = %h", Q);

        @(negedge CLK);
        A = 12'd1;

        @(posedge CLK);
        #2;
        if (Q !== 8'h3C) begin
            $fatal(1, "Address 1 failed: expected 3C, Q = %h", Q);
        end
        $display("Address 1 passed: Q = %h", Q);

        @(negedge CLK);
        CEN = 1'b0;
        WEN = 1'b0;
        A = 12'd4095;
        D = 8'h5A;

        @(negedge CLK);
        WEN = 1'b1;

        @(posedge CLK);
        #2;
        if (Q !== 8'h5A) begin
            $fatal(1, "Address 4095 failed: expected 5A, Q = %h", Q);
        end
        $display("Address 4095 passed: Q = %h", Q);

        @(negedge CLK);
        A = 12'd0;

        @(posedge CLK);
        #2;
        if (Q !== 8'hA5) begin
            $fatal(1, "Address 0 recheck failed: expected A5, Q = %h", Q);
        end
        $display("Address 0 recheck passed: Q = %h", Q);

        @(negedge CLK);
        CEN = 1'b1;
        WEN = 1'b0;
        A = 12'd0;
        D = 8'h00;

        @(negedge CLK);
        CEN = 1'b0;
        WEN = 1'b1;

        @(posedge CLK);
        #2;
        if (Q !== 8'hA5) begin
            $fatal(1, "Disabled write failed: expected A5, Q = %h", Q);
        end
        $display("Disabled write blocked: Q = %h", Q);

        $finish;
    end
endmodule