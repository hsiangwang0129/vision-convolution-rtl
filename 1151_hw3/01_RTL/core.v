
module core (                       //Don't modify interface
	input      		i_clk,
	input      		i_rst_n,
	input    	  	i_in_valid,
	input 	[31: 0] i_in_data,

	output	reg		o_in_ready,

	output	reg [ 7: 0]	o_out_data1,
	output	reg [ 7: 0]	o_out_data2,
	output	reg [ 7: 0]	o_out_data3,
	output	reg [ 7: 0]	o_out_data4,

	output	reg [11: 0] o_out_addr1,
	output	reg [11: 0] o_out_addr2,
	output	reg [11: 0] o_out_addr3,
	output	reg [11: 0] o_out_addr4,

	output	reg 		o_out_valid1,
	output	reg 		o_out_valid2,
	output	reg 		o_out_valid3,
	output	reg 		o_out_valid4,

	output	reg 		o_exe_finish
);

	reg [31:0] word_buf;
	reg word_pending;
	wire [7:0] sram_q;
	reg [1:0] byte_sel;
	reg [11:0] write_addr;
	wire sram_cen;
	wire sram_wen;
	wire [11:0] sram_addr;
	reg [11:0] read_addr;
	wire [7:0] sram_d;
	reg image_loaded;
	reg pixel_valid;
	reg [11:0] pixel_addr;
	reg pixel_lsb;
	reg read_pending;
	reg [11:0] read_tag;
	reg read_finished;

	assign sram_cen = !(i_rst_n && (word_pending || image_loaded));
	assign sram_wen = !(i_rst_n && word_pending);
	assign sram_addr = image_loaded ? read_addr : write_addr;
	assign sram_d = (byte_sel == 2'd0) ? word_buf[31:24] :
					(byte_sel == 2'd1) ? word_buf[23:16] :
					(byte_sel == 2'd2) ? word_buf[15:8] :
					word_buf[7:0];		

	sram_4096x8 u_image_sram (
		.CLK (i_clk),
		.CEN (sram_cen),
		.WEN (sram_wen),
		.A (sram_addr),
		.D (sram_d),
		.Q (sram_q)
	);

	always @(posedge i_clk or negedge i_rst_n) begin
		if (!i_rst_n) begin
			pixel_valid <= 1'b0;
			pixel_addr <= 12'd0;
			pixel_lsb <= 1'b0;
			read_pending <= 1'b0;
			read_tag <= 12'd0;
			read_finished <= 1'b0;
		end else begin
			read_pending <= image_loaded && !read_finished;
			if (image_loaded && !read_finished) begin
				read_tag <= read_addr;
				if (read_addr == 12'd4095)
					read_finished <= 1'b1;
			end
			pixel_valid <= read_pending;
			if (read_pending) begin
				pixel_addr <= read_tag;
				pixel_lsb <= sram_q[0];
			end
		end
	end

    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            o_in_ready <= 1'b0;
            o_out_data1 <= 8'b0;
            o_out_data2 <= 8'b0;
            o_out_data3 <= 8'b0;
            o_out_data4 <= 8'b0;
            o_out_addr1 <= 12'b0;
            o_out_addr2 <= 12'b0;
            o_out_addr3 <= 12'b0;
            o_out_addr4 <= 12'b0;
            o_out_valid1 <= 1'b0;
            o_out_valid2 <= 1'b0;
            o_out_valid3 <= 1'b0;
            o_out_valid4 <= 1'b0;
            o_exe_finish <= 1'b0;
			word_buf <= 32'b0;
			word_pending <= 1'b0;
			byte_sel <= 2'd0;
			write_addr <= 12'd0;
			read_addr <= 12'd0;
			image_loaded <= 1'b0;
        end else begin
			if(image_loaded) begin
				o_in_ready <= 1'b0;
				if (read_addr < 12'd4095)
					read_addr <= read_addr + 12'd1;
			end else if (word_pending) begin
					if (write_addr == 12'd4095) begin
						image_loaded <= 1'b1;
						word_pending <= 1'b0;
						o_in_ready <= 1'b0;
					end else begin
						write_addr <= write_addr + 12'd1;
					
					
						if(byte_sel == 2'd3) begin
							word_pending <= 1'b0;
							o_in_ready <= 1'b1;
						end else begin
							byte_sel <= byte_sel + 2'd1;
							o_in_ready <= 1'b0;
						end
					end
			end else if (i_in_valid && o_in_ready) begin
				word_buf <= i_in_data;
				word_pending <= 1'b1;
				byte_sel <= 2'd0;
				o_in_ready <= 1'b0;
			end else begin
				o_in_ready <= 1'b1;
			end
        end
    end
endmodule
