`timescale 1ns/1ps


module reset_tb;
    reg rst_n;
    reg clk;
    wire in_ready;
    wire [7:0] out_data1, out_data2, out_data3, out_data4;
    wire [11:0] out_addr1, out_addr2, out_addr3, out_addr4;
    wire out_valid1, out_valid2, out_valid3, out_valid4;
    wire exe_finish;


    core u_core (
        .i_clk      (clk),
        .i_rst_n    (rst_n),
        .i_in_valid (1'b0),
        .i_in_data  (32'b0),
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
        #22 $finish;
    end

    initial begin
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
    end
endmodule