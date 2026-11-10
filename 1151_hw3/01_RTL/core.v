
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
			multiply_pixel_weight =
				$signed({{7{pixel_signed[8]}}, pixel_signed}) *
				$signed({{8{weight_signed[7]}}, weight_signed});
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

        begin
            if (sum[20])
                round_and_clamp = 8'd0;
            else if (sum[19:7] >= 13'd255)
                round_and_clamp = 8'd255;
            else
                round_and_clamp =
                    sum[14:7] + {7'b0, sum[6]};
        end
    endfunction

	function [12:0] source_pixel_location;
		input [5:0] output_row;
		input [5:0] output_col;
		input [7:0] kernel_size;
		input [2:0] kernel_row;
		input [2:0] kernel_col;
		reg signed [7:0] output_row_signed;
		reg signed [7:0] output_col_signed;
		reg signed [7:0] kernel_row_signed;
		reg signed [7:0] kernel_col_signed;
		reg signed [7:0] pad_signed;
		reg signed [7:0] src_row;
		reg signed [7:0] src_col;
		reg inside_image;
		reg [11:0] source_addr;
		begin
			output_row_signed = $signed({2'b00, output_row});
			output_col_signed = $signed({2'b00, output_col});
			kernel_row_signed = $signed({5'b00000, kernel_row});
			kernel_col_signed = $signed({5'b00000, kernel_col});
			case (kernel_size)
				8'd3, 8'd4: pad_signed = 8'sd1;
				8'd5: pad_signed = 8'sd2;
				default: pad_signed = 8'sd0;
			endcase

			source_pixel_location = 13'd0;
			src_row = 8'sd0;
			src_col = 8'sd0;
			inside_image = 1'b0;
			source_addr = 12'd0;
			if ((kernel_size == 8'd3 || kernel_size == 8'd4 || kernel_size == 8'd5) &&
				kernel_row < kernel_size && kernel_col < kernel_size) begin
				// 1: Use the signed row inputs and padding to compute src_row.
				src_row = output_row_signed + kernel_row_signed - pad_signed;
				// 2: Use the signed column inputs and padding to compute src_col.
				src_col = output_col_signed + kernel_col_signed - pad_signed;
				// 3: Both source coordinates must be within 0 through 63.
				inside_image = (src_row >= 8'sd0 && src_row <= 8'sd63 &&
								src_col >= 8'sd0 && src_col <= 8'sd63);
				if (inside_image) begin
					// 4: Concatenate the six row bits and six column bits.
					source_addr = {src_row[5:0], src_col[5:0]};
				end
				source_pixel_location = {inside_image, source_addr};
			end
		end
	endfunction

	function [12:0] tile_pixel_location;
		input [5:0] output_row;
		input [5:0] output_col;
		input [7:0] kernel_size;
		input [2:0] tile_row;
		input [2:0] tile_col;
		reg signed [7:0] padding;
		reg signed [7:0] source_row;
		reg signed [7:0] source_col;
		begin
			padding = kernel_size == 8'd5 ? 8'sd2 : 8'sd1;
			source_row = $signed({2'b00, output_row}) +
				$signed({5'b00000, tile_row}) - padding;
			source_col = $signed({2'b00, output_col}) +
				$signed({5'b00000, tile_col}) - padding;
			tile_pixel_location = 13'd0;
			if (source_row >= 8'sd0 && source_row < 8'sd64 &&
				source_col >= 8'sd0 && source_col < 8'sd64)
				tile_pixel_location = {1'b1, source_row[5:0], source_col[5:0]};
		end
	endfunction

	wire mac_start;
	wire mac_pixel_valid;
	wire [7:0] mac_precision;
	reg mac_product_valid;
	reg mac_product_last;
	wire [7:0] tap_pixel_weight;
	wire tap_pixel_last;
	reg mac_busy;
	reg mac_finalize_pending;
	localparam [1:0] POINT_WAIT = 2'd0;
	localparam [1:0] POINT_START = 2'd1;
	localparam [1:0] POINT_RUN = 2'd2;
	localparam [1:0] POINT_DONE = 2'd3;
	reg [1:0] point_state;
	reg [4:0] mac_term_index;
	reg [4:0] mac_issue_index;
	reg mac_result_valid;
	reg [7:0] mac_kernel_size;
	reg [5:0] mac_output_row;
	reg [5:0] mac_output_col;
	reg [2:0] tap_row;
	reg [2:0] tap_col;
	reg [7:0] tile_mem [0:39];
	reg tile_ready;
	reg [5:0] tile_issue_count;
	reg [5:0] tile_capture_count;
	reg [2:0] tile_read_row, tile_read_col;
	reg [2:0] tile_write_row, tile_write_col;
	wire [3:0] tile_width;
	wire [5:0] tile_total;
	wire [5:0] tile_mac_addr;
	wire signed [15:0] lane_product [0:3];
	reg signed [15:0] lane_product_reg [0:3];
	reg signed [20:0] lane_sum [0:3];
	reg [7:0] lane_result [0:3];
	wire tap_pending;
	wire tap_sram_owned;
	wire tap_request_valid;
	wire tap_request_ready;
	wire [12:0] tap_location;
	wire tap_sram_cen;
	wire tap_sram_wen;
	wire [11:0] tap_sram_addr;
	wire [7:0] tap_sram_q;
	wire tap_pixel_valid;
	wire [7:0] tap_pixel_data;

	assign mac_start = i_rst_n && tap_sram_owned && !mac_busy &&
		(weight_total != 5'd0) && point_state == POINT_START;
	assign tile_width = {1'b0, mac_kernel_size[2:0]} + 4'd3;
	assign tile_total = mac_kernel_size == 8'd3 ? 6'd18 :
		mac_kernel_size == 8'd4 ? 6'd28 : 6'd40;
	assign tile_mac_addr = {tap_row, tap_col};
	assign tap_location = tile_pixel_location(mac_output_row, mac_output_col,
		mac_kernel_size, tile_read_row, tile_read_col);
	assign tap_sram_q = sram_q;
	assign mac_pixel_valid = i_rst_n && mac_busy && tile_ready &&
		mac_issue_index < weight_total && !mac_finalize_pending;
	assign tap_pixel_weight = weight_mem[mac_issue_index];
	assign tap_pixel_last = mac_issue_index == weight_total - 5'd1;
	assign tap_request_valid = i_rst_n && tap_sram_owned && mac_busy &&
		!tile_ready && tile_issue_count < tile_total;
	always @(posedge i_clk or negedge i_rst_n) begin
		if (!i_rst_n) begin
			point_state <= POINT_WAIT;
			mac_output_row <= 6'd0;
			mac_output_col <= 6'd0;
		end else begin
			case (point_state)
				POINT_WAIT: begin
					if (tap_sram_owned && weight_total != 5'd0)
						point_state <= POINT_START;
				end
				POINT_START: begin
					if (mac_start && weights_loaded && weight_total != 5'd0)
						point_state <= POINT_RUN;
				end
				POINT_RUN: begin
					if (mac_result_valid) begin
						if (mac_output_row == 6'd63 && mac_output_col == 6'd60) begin
							point_state <= POINT_DONE;
						end else begin
							if (mac_output_col == 6'd60) begin
								mac_output_row <= mac_output_row + 6'd1;
								mac_output_col <= 6'd0;
							end else begin
								mac_output_col <= mac_output_col + 6'd4;
							end
							point_state <= POINT_START;
						end
					end
				end
				POINT_DONE: point_state <= POINT_DONE;
				default: point_state <= POINT_WAIT;
			endcase
		end
	end

	source_pixel_reader u_source_reader (
		.i_clk (i_clk),
		.i_rst_n (i_rst_n),
		.i_request_valid (tap_request_valid),
		.i_inside_image (tap_location[12]),
		.i_source_addr (tap_location[11:0]),
		.i_sram_q (tap_sram_q),
		.o_request_ready (tap_request_ready),
		.o_sram_cen (tap_sram_cen),
		.o_sram_wen (tap_sram_wen),
		.o_sram_addr (tap_sram_addr),
		.o_pixel_valid (tap_pixel_valid),
		.o_pixel_data (tap_pixel_data)
	);

	assign tap_pending = mac_busy && !tile_ready && tile_issue_count != tile_capture_count;
	always @(posedge i_clk or negedge i_rst_n) begin
		if (!i_rst_n) begin
			tile_ready <= 1'b0;
			tile_issue_count <= 6'd0;
			tile_capture_count <= 6'd0;
			tile_read_row <= 3'd0;
			tile_read_col <= 3'd0;
			tile_write_row <= 3'd0;
			tile_write_col <= 3'd0;
		end else if (mac_start) begin
			tile_ready <= 1'b0;
			tile_issue_count <= 6'd0;
			tile_capture_count <= 6'd0;
			tile_read_row <= 3'd0;
			tile_read_col <= 3'd0;
			tile_write_row <= 3'd0;
			tile_write_col <= 3'd0;
		end else begin
			if (tap_request_valid && tap_request_ready) begin
				tile_issue_count <= tile_issue_count + 6'd1;
				if ({1'b0, tile_read_col} == tile_width - 4'd1) begin
					tile_read_col <= 3'd0;
					tile_read_row <= tile_read_row + 3'd1;
				end else begin
					tile_read_col <= tile_read_col + 3'd1;
				end
			end
			if (tap_pixel_valid && mac_busy && !tile_ready) begin
				tile_mem[{tile_write_row, tile_write_col}] <= tap_pixel_data;
				tile_capture_count <= tile_capture_count + 6'd1;
				if (tile_capture_count == tile_total - 6'd1)
					tile_ready <= 1'b1;
				if ({1'b0, tile_write_col} == tile_width - 4'd1) begin
					tile_write_col <= 3'd0;
					tile_write_row <= tile_write_row + 3'd1;
				end else begin
					tile_write_col <= tile_write_col + 3'd1;
				end
			end
		end
	end

	always @(posedge i_clk or negedge i_rst_n) begin
		if (!i_rst_n) begin
			mac_issue_index <= 5'd0;
			tap_row <= 3'd0;
			tap_col <= 3'd0;
		end else begin
			if (mac_start) begin
				mac_issue_index <= 5'd0;
				tap_row <= 3'd0;
				tap_col <= 3'd0;
			end else if (mac_pixel_valid) begin
				mac_issue_index <= mac_issue_index + 5'd1;
				if (tap_col == mac_kernel_size - 8'd1) begin
					tap_col <= 3'd0;
					tap_row <= tap_row + 3'd1;
				end else begin
					tap_col <= tap_col + 3'd1;
				end
			end
		end
	end

	assign mac_precision = (track_mode == 3'd2 || track_mode == 3'd4 ||
							  track_mode == 3'd6) ? 8'd8 : 8'd4;
	genvar lane;
	generate
		for (lane = 0; lane < 4; lane = lane + 1) begin : g_mac_lane
			localparam [5:0] LANE_OFFSET = lane;
			assign lane_product[lane] = multiply_pixel_weight(
				tile_mem[tile_mac_addr + LANE_OFFSET], tap_pixel_weight, mac_precision);
			always @(posedge i_clk or negedge i_rst_n) begin
				if (!i_rst_n) begin
					lane_product_reg[lane] <= 16'sd0;
					lane_sum[lane] <= 21'sd0;
					lane_result[lane] <= 8'd0;
				end else begin
					if (mac_pixel_valid)
						lane_product_reg[lane] <= lane_product[lane];
					if (mac_start)
						lane_sum[lane] <= 21'sd0;
					else if (mac_product_valid && mac_busy && !mac_finalize_pending)
						lane_sum[lane] <= accumulate_product(lane_sum[lane], lane_product_reg[lane]);
					if (mac_finalize_pending)
						lane_result[lane] <= round_and_clamp(lane_sum[lane]);
				end
			end
		end
	endgenerate

	always @(posedge i_clk or negedge i_rst_n) begin
		if (!i_rst_n) begin
			mac_product_valid <= 1'b0;
			mac_product_last <= 1'b0;
		end else begin
			mac_product_valid <= mac_pixel_valid;
			if (mac_pixel_valid)
				mac_product_last <= tap_pixel_last;
		end
	end

	always @(posedge i_clk or negedge i_rst_n) begin
		if (!i_rst_n) begin
			mac_busy <= 1'b0;
			mac_term_index <= 5'd0;
			mac_result_valid <= 1'b0;
			mac_finalize_pending <= 1'b0;
		end else begin
			mac_result_valid <= 1'b0;
			if (!mac_busy) begin
				if (mac_start && weights_loaded && weight_total != 5'd0) begin
					mac_busy <= 1'b1;
					mac_term_index <= 5'd0;
				end
			end else if (mac_finalize_pending) begin
				mac_result_valid <= 1'b1;
				mac_busy <= 1'b0;
				mac_finalize_pending <= 1'b0;
			end else if (mac_product_valid) begin
				mac_term_index <= mac_term_index + 5'd1;
				if (mac_product_last) begin
					mac_finalize_pending <= 1'b1;
				end
			end
		end
	end

	always @* begin
		case (track_mode)
			3'd1, 3'd2: begin
				weight_total = 5'd9;
				mac_kernel_size = 8'd3;
			end
			3'd3, 3'd4: begin
				weight_total = 5'd16;
				mac_kernel_size = 8'd4;
			end
			3'd5, 3'd6: begin
				weight_total = 5'd25;
				mac_kernel_size = 8'd5;
			end
			default: begin
				weight_total = 5'd0;
				mac_kernel_size = 8'd0;
			end
		endcase
	end

	reg config_sent;
	wire scan_done;
	assign scan_done = read_finished && !read_pending &&
					   !pixel_valid && !candidate_valid;
	// SRAM 1: Require the scanner and its pending data to finish before handoff.
	assign tap_sram_owned = i_rst_n && image_loaded && weights_loaded && scan_done;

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

	// SRAM 2: Use the reader's active-low enable while it owns SRAM.
	assign sram_cen = tap_sram_owned ? tap_sram_cen : !(i_rst_n && (word_pending || image_loaded));
	// SRAM 3: Select the reader's read-only WEN while it owns SRAM.
	assign sram_wen = tap_sram_owned ? 1'b1 : !(i_rst_n && word_pending);
	// SRAM 4: Select the reader's latched address while it owns SRAM.
	assign sram_addr = tap_sram_owned ? tap_sram_addr : (image_loaded ? read_addr : write_addr);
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
			o_out_data3 <= 8'd0;
			o_out_data4 <= 8'd0;
			o_out_addr2 <= 12'd0;
			o_out_addr3 <= 12'd0;
			o_out_addr4 <= 12'd0;
			o_out_valid3 <= 1'b0;
			o_out_valid4 <= 1'b0;
			if (point_state == POINT_DONE)
				o_exe_finish <= 1'b1;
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
			end else if (config_sent && mac_result_valid) begin
				o_out_data1 <= lane_result[0];
				o_out_data2 <= lane_result[1];
				o_out_data3 <= lane_result[2];
				o_out_data4 <= lane_result[3];
				o_out_addr1 <= {mac_output_row, mac_output_col};
				o_out_addr2 <= {mac_output_row, mac_output_col} + 12'd1;
				o_out_addr3 <= {mac_output_row, mac_output_col} + 12'd2;
				o_out_addr4 <= {mac_output_row, mac_output_col} + 12'd3;
				o_out_valid1 <= 1'b1;
				o_out_valid2 <= 1'b1;
				o_out_valid3 <= 1'b1;
				o_out_valid4 <= 1'b1;
			end
		end
	end

endmodule

module source_pixel_reader (
	input i_clk,
	input i_rst_n,
	input i_request_valid,
	input i_inside_image,
	input [11:0] i_source_addr,
	input [7:0] i_sram_q,
	output o_request_ready,
	output o_sram_cen,
	output o_sram_wen,
	output [11:0] o_sram_addr,
	output reg o_pixel_valid,
	output reg [7:0] o_pixel_data
);
	reg read_valid;
	reg read_inside;
	reg capture_valid;
	reg capture_inside;
	reg [11:0] request_addr;

	assign o_request_ready = i_rst_n;
	assign o_sram_addr = request_addr;
	assign o_sram_cen = !(i_rst_n && read_valid && read_inside);
	// 2: This reader must never write SRAM; choose the read-only WEN value.
	assign o_sram_wen = 1'b1;

	always @(posedge i_clk or negedge i_rst_n) begin
		if (!i_rst_n) begin
			read_valid <= 1'b0;
			read_inside <= 1'b0;
			capture_valid <= 1'b0;
			capture_inside <= 1'b0;
			request_addr <= 12'd0;
			o_pixel_valid <= 1'b0;
			o_pixel_data <= 8'd0;
		end else begin
			read_valid <= i_request_valid && o_request_ready;
			if (i_request_valid && o_request_ready) begin
				request_addr <= i_source_addr;
				read_inside <= i_inside_image;
			end
			capture_valid <= read_valid;
			capture_inside <= read_inside;
			o_pixel_valid <= capture_valid;
			if (capture_valid)
				o_pixel_data <= capture_inside ? i_sram_q : 8'd0;
		end
	end
endmodule
