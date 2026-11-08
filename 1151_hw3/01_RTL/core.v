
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
	reg start_valid;
	reg [11:0] start_addr;
	reg [10:0] start_window;
	reg k_symbol_valid;
	reg [10:0] k_symbol;
	reg [3:0] k_count;
	reg k_collecting;
	reg [7:0] k_value;
	reg k_value_valid;
	reg w_symbol_valid;
	reg [10:0] w_symbol;
	reg [3:0] w_count;
	reg w_collecting;
	reg [7:0] w_value;
	reg w_value_valid;
	reg [12:0] stop_symbol;
	reg stop_symbol_valid;
	reg [3:0] stop_count;
	reg stop_collecting;
	reg stop_match;
	reg stop_check_valid;
	reg [45:0] barcode_window;
	wire [45:0] barcode_next;
	reg [45:0] candidate_bits;
	reg [11:0] candidate_addr;
	reg candidate_valid;
	reg barcode_verified;
	reg [45:0] verified_bits;
	reg [11:0] verified_addr;

	reg [2:0] candidate_mode, track_mode;
	reg [4:0] track_col;
	reg [5:0] track_row;
	reg [3:0] track_count;
	reg height_found;

	reg [7:0] weight_mem [0:24];
	reg [4:0] weight_count;
	reg [4:0] weight_total;
	reg weights_loaded;

	function signed [7:0] decode_weight;
		input [7:0] raw_byte;
		input [7:0] precision;
		begin
			case (precision)
				8'd4: decode_weight = $signed({raw_byte[7:4], 4'b0000});
				8'd8: decode_weight = $signed(raw_byte);
				default: decode_weight = 8'sd0;
			endcase
		end
	endfunction

	function signed [15:0] multiply_pixel_weight;
		input [7:0] pixel;
		input [7:0] raw_weight;
		input [7:0] precision;

		reg signed [8:0] pixel_signed;
		reg signed [7:0] weight_signed;

		begin
			pixel_signed = $signed({1'b0, pixel});
			weight_signed = decode_weight(raw_weight, precision);
			multiply_pixel_weight = pixel_signed * weight_signed;
		end
	endfunction

	function signed [20:0] accumulate_product;
		input signed [20:0] current_sum;
		input signed [15:0] product;

		reg signed [20:0] product_extended;

		begin
			product_extended = $signed({{5{product[15]}}, product});
			accumulate_product = current_sum + product_extended;
		end
	endfunction

	function [7:0] round_and_clamp;
		input signed [20:0] sum;

		reg signed [21:0] extended_sum;
		reg signed [21:0] magnitude;
		reg signed [21:0] rounded_magnitude;
		reg signed [21:0] rounded_value;

		begin
			extended_sum = $signed({sum[20], sum});

			magnitude = (extended_sum < 22'sd0)
                    ? -extended_sum
                    : extended_sum;

			rounded_magnitude = (magnitude + 22'sd64) >> 7;

			rounded_value = (extended_sum < 22'sd0)
							? -rounded_magnitude
							: rounded_magnitude;

			if (rounded_value < 22'sd0)
				round_and_clamp = 8'd0;
			else if (rounded_value > 22'sd255)
				round_and_clamp = 8'd255;
			else
				round_and_clamp = rounded_value[7:0];
		end
	endfunction

	always @* begin
		case (track_mode)
			3'd1, 3'd2: weight_total = 5'd9;
			3'd3, 3'd4: weight_total = 5'd16;
			3'd5, 3'd6: weight_total = 5'd25;
			default: weight_total = 5'd0;
		endcase
	end

	reg config_sent;
	wire scan_done;
	assign scan_done = read_finished && !read_pending &&
					   !pixel_valid && !candidate_valid;

	always @* begin
		candidate_mode = 3'd0;
		case (candidate_bits[34:13])
			{11'b10010011000, 11'b10010001100}: candidate_mode = 3'd1;
			{11'b10010011000, 11'b10001100100}: candidate_mode = 3'd2;
			{11'b10010001100, 11'b10010001100}: candidate_mode = 3'd3;
			{11'b10010001100, 11'b10001100100}: candidate_mode = 3'd4;
			{11'b10001001100, 11'b10010001100}: candidate_mode = 3'd5;
			{11'b10001001100, 11'b10001100100}: candidate_mode = 3'd6;
			default: candidate_mode = 3'd0;
		endcase
	end

	wire [5:0] candidate_col;
	wire [5:0] candidate_row;
	assign candidate_col = candidate_addr[5:0];
	assign candidate_row = candidate_addr[11:6];

	assign barcode_next = {barcode_window[44:0], pixel_lsb};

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
			word_buf <= 32'b0;
			word_pending <= 1'b0;
			byte_sel <= 2'd0;
			write_addr <= 12'd0;
			read_addr <= 12'd0;
			image_loaded <= 1'b0;
			weight_count <= 5'd0;
			weights_loaded <= 1'b0;
        end else begin
			if (image_loaded) begin
				o_in_ready <= 1'b0;
				if (read_addr < 12'd4095)
					read_addr <= read_addr + 12'd1;

				if (config_sent && height_found &&
					!o_out_valid1 && !weights_loaded) begin
					o_in_ready <= 1'b1;
					if (i_in_valid && o_in_ready) begin
						weight_mem[weight_count] <= i_in_data[31:24];
						if (weight_count + 5'd1 < weight_total)
							weight_mem[weight_count + 5'd1] <= i_in_data[23:16];
						if (weight_count + 5'd2 < weight_total)
							weight_mem[weight_count + 5'd2] <= i_in_data[15:8];
						if (weight_count + 5'd3 < weight_total)
							weight_mem[weight_count + 5'd3] <= i_in_data[7:0];

						if (weight_count + 5'd4 >= weight_total) begin
							weight_count <= weight_total;
							weights_loaded <= 1'b1;
							o_in_ready <= 1'b0;
						end else begin
							weight_count <= weight_count + 5'd4;
						end
					end
				end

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

	always @(posedge i_clk or negedge i_rst_n) begin
		if (!i_rst_n) begin
			start_window <= 11'b0;
			start_valid <= 1'b0;
			start_addr <= 12'd0;
		end else begin
			start_valid <= 1'b0;

			if (pixel_valid) begin
				if (pixel_addr[5:0] == 6'd0)
					start_window <= {10'b0, pixel_lsb};
				else
					start_window <= {start_window[9:0], pixel_lsb};

				if ((pixel_addr[5:0] >= 6'd10) &&
					({start_window[9:0], pixel_lsb} ==
					 11'b11010011100)) begin
					start_valid <= 1'b1;
					start_addr <= pixel_addr - 12'd10;
				end
			end
		end
	end
 
	always @(posedge i_clk or negedge i_rst_n) begin
		if (!i_rst_n) begin
			k_symbol_valid <= 1'b0;
			k_symbol <= 11'b0;
			k_count <= 4'b0;
			k_collecting <= 1'b0;
		end else begin
			k_symbol_valid <= 1'b0;

			if (pixel_valid) begin
				if (pixel_addr[5:0] == 6'd0) begin
					k_collecting <= 1'b0;
					k_count <= 4'd0;
				end else if(!k_count && start_valid) begin
					k_count <= 4'b1;
					k_collecting <= 1'b1;
					k_symbol <= {k_symbol[9:0], pixel_lsb};
				end else if(k_collecting) begin
					k_symbol <= {k_symbol[9:0], pixel_lsb};

					if(k_count == 4'd10) begin
						k_symbol_valid <= 1'b1;
						k_collecting <= 1'b0;
						k_count <= 4'b0;
					end else begin
						k_count <= k_count + 1;
					end
				end
			end
		end
	end

	always @(posedge i_clk or negedge i_rst_n) begin
		if (!i_rst_n) begin
			k_value <= 8'd0;
			k_value_valid <= 1'b0;
		end else begin
			k_value_valid <= 1'b0;

			if (k_symbol_valid) begin
				case (k_symbol)
					11'b10010011000: begin
						k_value <= 8'd3;
						k_value_valid <= 1'b1;
					end
					11'b10010001100: begin
						k_value <= 8'd4;
						k_value_valid <= 1'b1;
					end
					11'b10001001100: begin
						k_value <= 8'd5;
						k_value_valid <= 1'b1;
					end
					default: begin
						k_value <= 8'd0;
						k_value_valid <= 1'b1;
					end
				endcase
			end
		end
	end

	// W starts on K symbol completion; waiting for k_value_valid skips its first bit.
	always @(posedge i_clk or negedge i_rst_n) begin
		if (!i_rst_n) begin
			w_symbol_valid <= 1'b0;
			w_symbol <= 11'b0;
			w_count <= 4'd0;
			w_collecting <= 1'b0;
		end else begin
			w_symbol_valid <= 1'b0;

			if (pixel_valid) begin
				if (pixel_addr[5:0] == 6'd0) begin
					w_collecting <= 1'b0;
					w_count <= 4'd0;
				end else if (!w_count && k_symbol_valid) begin
					w_count <= 4'd1;
					w_collecting <= 1'b1;
					w_symbol <= {10'b0, pixel_lsb};
				end else if (w_collecting) begin
					w_symbol <= {w_symbol[9:0], pixel_lsb};
					if (w_count == 4'd10) begin
						w_symbol_valid <= 1'b1;
						w_collecting <= 1'b0;
						w_count <= 4'd0;
					end else begin
						w_count <= w_count + 4'd1;
					end
				end
			end
		end
	end

	// W accepts only 04/08; valid reports completion, not configuration legality.
	always @(posedge i_clk or negedge i_rst_n) begin
		if (!i_rst_n) begin
			w_value <= 8'd0;
			w_value_valid <= 1'b0;
		end else begin
			w_value_valid <= 1'b0;
			if (w_symbol_valid) begin
				w_value_valid <= 1'b1;
				case (w_symbol)
					11'b10010001100: w_value <= 8'd4;
					11'b10001100100: w_value <= 8'd8;
					default: w_value <= 8'd0;
				endcase
			end
		end
	end

	always @(posedge i_clk or negedge i_rst_n) begin
		if (!i_rst_n) begin
			stop_symbol <= 13'b0;
			stop_symbol_valid <= 1'b0;
			stop_count <= 4'd0;
			stop_collecting <= 1'b0;
		end else begin
			stop_symbol_valid <= 1'b0;
			if (pixel_valid) begin
				if (pixel_addr[5:0] == 6'd0) begin
					stop_collecting <= 1'b0;
					stop_count <= 4'd0;
				end else if (!stop_count && w_symbol_valid) begin
					stop_symbol <= {12'b0, pixel_lsb};
					stop_count <= 4'd1;
					stop_collecting <= 1'b1;
				end else if (stop_collecting) begin
					stop_symbol <= {stop_symbol[11:0], pixel_lsb};
					if (stop_count == 4'd12) begin
						stop_symbol_valid <= 1'b1;
						stop_collecting <= 1'b0;
						stop_count <= 4'd0;
					end else begin
						stop_count <= stop_count + 4'd1;
					end
				end
			end
		end
	end

	always @(posedge i_clk or negedge i_rst_n) begin
		if (!i_rst_n) begin
			stop_match <= 1'b0;
			stop_check_valid <= 1'b0;
		end else begin
			stop_check_valid <= 1'b0;
			if (stop_symbol_valid) begin
				stop_match <= (stop_symbol == 13'b1100011101011);
				stop_check_valid <= 1'b1;
			end
		end
	end

	always @(posedge i_clk or negedge i_rst_n) begin
		if (!i_rst_n) begin
			barcode_window <= 46'd0;
			candidate_bits <= 46'd0;
			candidate_addr <= 12'd0;
			candidate_valid <= 1'b0;
		end else begin
			candidate_valid <= 1'b0;

			if (pixel_valid) begin

				if (pixel_addr[5:0] == 6'd0)
					barcode_window <= {45'd0, pixel_lsb};
				else
					barcode_window <= barcode_next;

				if ((pixel_addr[5:0] >= 6'd45) &&
					(barcode_next[45:35] == 11'b11010011100) &&
					(barcode_next[12:0] == 13'b1100011101011)) begin
					candidate_bits <= barcode_next;
					candidate_addr <= pixel_addr - 12'd45;
					candidate_valid <= 1'b1;
				end
			end
		end
	end

	always @(posedge i_clk or negedge i_rst_n) begin
		if (!i_rst_n) begin
			barcode_verified <= 1'b0;
			verified_bits <= 46'd0;
			verified_addr <= 12'd0;
			height_found <= 1'b0;
			track_mode <= 3'd0;
			track_col <= 5'd0;
			track_row <= 6'd0;
			track_count <= 4'd0;
		end else begin
			barcode_verified <= 1'b0;
			if (candidate_valid && candidate_mode != 3'd0 && !height_found) begin
				if ((track_count != 4'd0) &&
					(candidate_mode == track_mode) &&
					(candidate_col == track_col) &&
					(candidate_row == track_row + 6'd1)) begin
					track_count <= track_count + 4'd1;
					if (track_count == 4'd9) begin
						barcode_verified <= 1'b1;
						verified_bits <= candidate_bits;
						verified_addr <= candidate_addr - 12'd576;
						height_found <= 1'b1;
					end
				end else begin
					track_mode <= candidate_mode;
					track_col <= candidate_col[4:0];
					track_count <= 4'd1;
				end
				track_row <= candidate_row;
			end
		end
	end

	always @(posedge i_clk or negedge i_rst_n) begin
		if (!i_rst_n) begin
			config_sent <= 1'b0;
			o_out_data1 <= 8'd0;
			o_out_data2 <= 8'd0;
			o_out_data3 <= 8'd0;
			o_out_data4 <= 8'd0;
			o_out_addr1 <= 12'd0;
			o_out_addr2 <= 12'd0;
			o_out_addr3 <= 12'd0;
			o_out_addr4 <= 12'd0;
			o_out_valid1 <= 1'b0;
			o_out_valid2 <= 1'b0;
			o_out_valid3 <= 1'b0;
			o_out_valid4 <= 1'b0;
			o_exe_finish <= 1'b0;
		end else begin
			o_out_valid1 <= 1'b0;
			o_out_valid2 <= 1'b0;
			if (!config_sent &&
				(barcode_verified || (scan_done && !height_found))) begin
				config_sent <= 1'b1;
				o_out_valid1 <= 1'b1;
				o_out_valid2 <= 1'b1;
				if (barcode_verified) begin
					case (track_mode)
						3'd1: {o_out_data1, o_out_data2} <= {8'd3, 8'd4};
						3'd2: {o_out_data1, o_out_data2} <= {8'd3, 8'd8};
						3'd3: {o_out_data1, o_out_data2} <= {8'd4, 8'd4};
						3'd4: {o_out_data1, o_out_data2} <= {8'd4, 8'd8};
						3'd5: {o_out_data1, o_out_data2} <= {8'd5, 8'd4};
						3'd6: {o_out_data1, o_out_data2} <= {8'd5, 8'd8};
						default: {o_out_data1, o_out_data2} <= 16'd0;
					endcase
				end else begin
					o_out_data1 <= 8'd0;
					o_out_data2 <= 8'd0;
					o_exe_finish <= 1'b1;
				end
			end
		end
	end

endmodule
