module blockRAM #(
    parameter           ADDR_WIDTH = 7,
    parameter           NUM_OF_WORDS = 128,
    parameter           DATA_WIDTH = 64
) (
    input               clk,

    input [ADDR_WIDTH-1:0]         addr_a,
    output reg [DATA_WIDTH-1:0]   dout_a,

    input [ADDR_WIDTH-1:0]         addr_b,
    input               we_b,
    input [DATA_WIDTH-1:0]        din_b
);
    integer i;
    reg [DATA_WIDTH-1:0] mem [0:NUM_OF_WORDS-1];

    initial begin
        for (i = 0; i < NUM_OF_WORDS; i = i+1) mem[i] <= 0;
    end

    always @(posedge clk) begin
        if (we_b) begin
            mem[addr_b] <= din_b;
        end

        dout_a <= mem[addr_a];
    end
endmodule

module FIFO #(
    parameter           ENTRIES = 128,
    parameter           DATA_WIDTH = 64,
    parameter           ENTRY_ADDR_WIDTH = $clog2(ENTRIES)
) (
    input               clk, reset_n,

    output reg          fifo_empty_o, fifo_full_o,
    input               read_new_entry_i,
    input               write_enable_i,
    input [DATA_WIDTH-1:0]          data_i,
    output reg [DATA_WIDTH-1:0]     data_o,
    output reg                      dout_valid_o,

    output reg [ENTRY_ADDR_WIDTH-1:0]         entry_count_o
);
    // Constants
    localparam          MAX_INDEX = ENTRIES-1;

    // State Read/Write
    localparam          READ_EMPTY = 2'b00;
    localparam          READ_IDLE = 2'b01;
    localparam          READ_OUT = 2'b10;

    localparam          WRITE_AVALIABLE = 1'b0;
    localparam          WRITE_FULL = 1'b1;

    // Memory and memory i/o
    wire [ENTRY_ADDR_WIDTH-1:0] bram_addr_a, bram_addr_b;
    wire [DATA_WIDTH-1:0]       bram_dout_a;
    reg [DATA_WIDTH-1:0]        bram_din_b;
    reg                         bram_write_enable;

    blockRAM #(.ADDR_WIDTH(ENTRY_ADDR_WIDTH), .NUM_OF_WORDS(ENTRIES), .DATA_WIDTH(DATA_WIDTH))
        M_BLOCKRAM(.clk(clk), .addr_a(bram_addr_a), .dout_a(bram_dout_a), 
                    .addr_b(bram_addr_b), .we_b(bram_write_enable), .din_b(bram_din_b));

    // Registers
    reg [1:0]           read_state, read_state_next;
    reg                 write_state, write_state_next;
    reg [ENTRY_ADDR_WIDTH-1:0]    read_index, read_index_next, write_index, write_index_next;
    reg [ENTRY_ADDR_WIDTH:0]    entry_count, entry_count_next;

    always @(posedge clk or negedge reset_n) begin
        if (reset_n == 1'b0) begin
            read_state <= 0;
            write_state <= 0;
            read_index <= 0;
            write_index <= 0;
            entry_count <= 0;
        end
        else begin
            read_state <= read_state_next;
            write_state <= write_state_next;
            read_index <= read_index_next;
            write_index <= write_index_next;
            entry_count <= entry_count_next;
        end
    end
    
    assign bram_addr_a = read_index;
    assign bram_addr_b = write_index;

    // State Transition
    always @(*) begin
        case(read_state)
            READ_EMPTY: begin
                if (write_enable_i) read_state_next = READ_IDLE;
                else if (~write_enable_i) read_state_next = READ_EMPTY;
                else read_state_next = 2'bx;
            end
            READ_IDLE: begin
                if (read_new_entry_i) read_state_next = READ_OUT;
                else if (~read_new_entry_i) read_state_next = READ_IDLE;
                else read_state_next = 2'bx;
            end
            READ_OUT: begin
                if (read_new_entry_i) begin
                    if (entry_count <= 1) begin
                        if (write_enable_i) read_state_next = READ_OUT;
                        else if (~write_enable_i) read_state_next = READ_EMPTY;
                        else read_state_next = 2'bx;
                    end
                    else if (entry_count > 1) read_state_next = READ_OUT;
                    else read_state_next = 2'bx;
                end
                else if (~read_new_entry_i) begin
                    if (entry_count == 0) read_state_next = READ_EMPTY;
                    else if (entry_count != 0) read_state_next = READ_IDLE;
                    else read_state_next = 2'bx;
                end
                else read_state_next = 2'bx;
            end
            default: read_state_next = 2'bx;
        endcase

        case(write_state)
            WRITE_AVALIABLE: begin
                if (write_enable_i) begin
                    if (entry_count == MAX_INDEX) write_state_next = WRITE_FULL;
                    else if (entry_count != MAX_INDEX) write_state_next = WRITE_AVALIABLE;
                    else write_state_next = 1'bx;
                end
                else if (~write_enable_i) write_state_next = WRITE_AVALIABLE;
                else write_state_next = 1'bx;
            end
            WRITE_FULL: begin
                if (read_new_entry_i) write_state_next = WRITE_AVALIABLE;
                else if (~read_new_entry_i) write_state_next = WRITE_FULL;
                else write_state_next = 1'bx;
            end
            default: write_state_next = 1'bx;
        endcase
    end

    // State Operation
    always @(*) begin
        bram_din_b = data_i;

        case(read_state)
            READ_EMPTY: begin
                read_index_next = read_index;
            end
            READ_IDLE: begin
                if (read_new_entry_i) read_index_next = read_index+1;
                else if (~read_new_entry_i) read_index_next = read_index;
                else read_index_next = {(ENTRY_ADDR_WIDTH){1'bx}};
            end
            READ_OUT: begin
                if (read_new_entry_i) begin
                    if (entry_count <= 1) begin
                        if (write_enable_i) read_index_next = read_index+1;
                        else if (~write_enable_i) read_index_next = read_index;
                        else read_index_next = {(ENTRY_ADDR_WIDTH){1'bx}};
                    end
                    else if (entry_count > 1) read_index_next = read_index+1;
                    else read_index_next = {(ENTRY_ADDR_WIDTH){1'bx}};
                end
                else if (~read_new_entry_i) read_index_next = read_index;
                else read_index_next = {(ENTRY_ADDR_WIDTH){1'bx}};
            end
            default: begin
                read_index_next = {(ENTRY_ADDR_WIDTH){1'bx}};
            end
        endcase

        case(write_state)
            WRITE_AVALIABLE: begin
                if (write_enable_i) begin bram_write_enable = 1'b1; write_index_next = write_index+1; end
                else if (~write_enable_i) begin bram_write_enable = 1'b0; write_index_next = write_index; end
                else begin bram_write_enable = 1'bx;  write_index_next = {(ENTRY_ADDR_WIDTH){1'bx}}; end
            end
            WRITE_FULL: begin
                write_index_next = write_index;
                bram_write_enable = 1'b0;
            end
            default: begin
                write_index_next = {(ENTRY_ADDR_WIDTH){1'bx}};
                bram_write_enable = 1'bx;
            end
        endcase

        if (read_new_entry_i && write_enable_i) begin
            if (entry_count == 0) entry_count_next = entry_count+1; // +1
            else if (entry_count != 0) entry_count_next = entry_count; // +1 -1
            else entry_count_next = {(ENTRY_ADDR_WIDTH+1){1'bx}};
        end
        else if (read_new_entry_i && ~write_enable_i) begin
            if (entry_count == 0) entry_count_next = entry_count;
            else if (entry_count != 0) entry_count_next = entry_count-1; // -1
            else entry_count_next = {(ENTRY_ADDR_WIDTH+1){1'bx}};
        end
        else if (~read_new_entry_i && write_enable_i) begin
            if (write_state == WRITE_FULL) entry_count_next = entry_count;
            else if (write_state != WRITE_FULL) entry_count_next = entry_count+1; // +1
            else entry_count_next = {(ENTRY_ADDR_WIDTH+1){1'bx}};
        end
        else if (~read_new_entry_i && ~write_enable_i) begin
            entry_count_next = entry_count;
        end
        else begin
            entry_count_next = {(ENTRY_ADDR_WIDTH+1){1'bx}};
        end
    end

    // State Output
    always @(*) begin
        entry_count_o = entry_count;
        data_o = bram_dout_a;

        case(read_state)
            READ_EMPTY: begin
                fifo_empty_o = 1'b1;
                dout_valid_o = 1'b0;
            end
            READ_IDLE: begin
                fifo_empty_o = 1'b0;
                dout_valid_o = 1'b0;
            end
            READ_OUT: begin
                fifo_empty_o = (entry_count == 0);
                dout_valid_o = 1'b1;
            end
            default: begin
                fifo_empty_o = 1'bx;
                dout_valid_o = 1'bx;
            end
        endcase

        case(write_state)
            WRITE_AVALIABLE: begin
                fifo_full_o = 1'b0;
            end
            WRITE_FULL: begin
                fifo_full_o = 1'b1;
            end
            default: begin
                fifo_full_o = 1'bx;
            end
        endcase
    end
endmodule

module buffering #(
    parameter           DATA_WIDTH = 64,
    parameter           AXIS_BUFFERS = 9,
    parameter           COUNTER_WIDTH = $clog2(AXIS_BUFFERS+1)
) (
    input               clk, reset_n,

    input                   write_enable_i,
    input [DATA_WIDTH-1:0]  din_i,
    output reg              full_o,

    input                       read_next_i,
    output reg [DATA_WIDTH-1:0] dout_o,
    output reg                  ready_o,
    output reg [COUNTER_WIDTH-1:0] count_o
);
    // Constants
    localparam          BUFFER_MAX_INDEX = AXIS_BUFFERS-1;


    // State
    localparam                  EMPTY = 2'b00;
    localparam                  BUFFERING = 2'b01;
    localparam                  READY = 2'b10;

    // Registers (data)
    reg [DATA_WIDTH-1:0]  data_buf         [0:AXIS_BUFFERS-1];
    reg [DATA_WIDTH-1:0]  data_buf_next    [0:AXIS_BUFFERS-1];

    reg [COUNTER_WIDTH-1:0] buf_count, buf_count_next;

    integer             buffer_index;

    always @(posedge clk or negedge reset_n) begin
        if (reset_n == 1'b0) begin
            buf_count <= 0;
            for (buffer_index = 0; buffer_index < AXIS_BUFFERS; buffer_index = buffer_index+1) begin
                data_buf[buffer_index] <= 0;
            end
        end
        else begin
            buf_count <= buf_count_next;
            for (buffer_index = 0; buffer_index < AXIS_BUFFERS; buffer_index = buffer_index+1) begin
                data_buf[buffer_index] <= data_buf_next[buffer_index];
            end
        end
    end

    integer             update_index;
    always @(*) begin
        buf_count_next = buf_count;
        for (update_index = 0; update_index < AXIS_BUFFERS; update_index = update_index+1) begin
            data_buf_next[update_index] = data_buf[update_index];
        end

        if (read_next_i && buf_count > 0) begin
            for (update_index = 0; update_index < AXIS_BUFFERS-1; update_index = update_index+1) begin
                data_buf_next[update_index] = data_buf[update_index+1];
            end
            data_buf_next[AXIS_BUFFERS-1] = {DATA_WIDTH{1'b0}};
            buf_count_next = buf_count-1;
        end

        if (write_enable_i && buf_count < AXIS_BUFFERS) begin
            if (read_next_i && buf_count <= 1) begin
                data_buf_next[0] = din_i;
                buf_count_next = 1;
            end
            else if (read_next_i && buf_count > 1) begin
                data_buf_next[buf_count-1] = din_i;
                buf_count_next = buf_count;
            end
            else if (~read_next_i) begin
                data_buf_next[buf_count] = din_i;
                buf_count_next = buf_count + 1;
            end
            else begin
                data_buf_next[buf_count] = {DATA_WIDTH{1'bx}};
                buf_count_next = {COUNTER_WIDTH{1'bx}};
            end
        end
    end

    // Output
    always @(*) begin
        if (buf_count > 0) begin
            dout_o = data_buf[0];
            full_o = (buf_count == AXIS_BUFFERS) ? 1'b1 : 1'b0;
            ready_o = 1'b1;
            count_o = buf_count;
        end else begin
            dout_o = {DATA_WIDTH{1'b0}};
            full_o = 1'b0;
            ready_o = 1'b0;
            count_o = buf_count;
        end
    end
endmodule

module block(inp_north, inp_west, clk, rst, outp_south, outp_east, result);
   input  [7:0] inp_north, inp_west;
   output reg [7:0] outp_south, outp_east;
   input clk, rst;
   output reg [31:0] result;
   wire [15:0] multi;

   always @(posedge rst or posedge clk) begin
      if(rst) begin
         result <= 0;
         outp_east <= 0;
         outp_south <= 0;
      end
      else begin
         result <= multi + result;
         outp_east <= inp_west;
         outp_south <= inp_north;
      end
   end

   assign multi = inp_west * inp_north;

endmodule

module systolic_array(inp_west0, inp_west4, inp_west8, inp_west12,
            inp_north0, inp_north1, inp_north2, inp_north3,
            result0, result1, result2, result3, 
            result4, result5, result6, result7, 
            result8, result9, result10, result11, 
            result12, result13, result14, result15,
            clk, rst/*, done*/);
   
   input [7:0] inp_west0, inp_west4, inp_west8, inp_west12,
            inp_north0, inp_north1, inp_north2, inp_north3;
   // output reg done; // 혹시 Done을 Last로 써도 되는지..
   input clk, rst;

   output wire [31:0] result0, result1, result2, result3, result4, result5, result6, result7, result8, result9, result10, result11, result12, result13, result14, result15;

   //reg [3:0] count;
   
   wire [7:0] inp_north0, inp_north1, inp_north2, inp_north3;
   wire [7:0] inp_west0, inp_west4, inp_west8, inp_west12;
   wire [7:0] outp_south0, outp_south1, outp_south2, outp_south3, outp_south4, outp_south5, outp_south6, outp_south7, outp_south8, outp_south9, outp_south10, outp_south11, outp_south12, outp_south13, outp_south14, outp_south15;
   wire [7:0] outp_east0, outp_east1, outp_east2, outp_east3, outp_east4, outp_east5, outp_east6, outp_east7, outp_east8, outp_east9, outp_east10, outp_east11, outp_east12, outp_east13, outp_east14, outp_east15;

   //from north and west
   block P0 (inp_north0, inp_west0, clk, rst, outp_south0, outp_east0, result0);
   //from north
   block P1 (inp_north1, outp_east0, clk, rst, outp_south1, outp_east1, result1);
   block P2 (inp_north2, outp_east1, clk, rst, outp_south2, outp_east2, result2);
   block P3 (inp_north3, outp_east2, clk, rst, outp_south3, outp_east3, result3);
   
   //from west
   block P4 (outp_south0, inp_west4, clk, rst, outp_south4, outp_east4, result4);
   block P8 (outp_south4, inp_west8, clk, rst, outp_south8, outp_east8, result8);
   block P12 (outp_south8, inp_west12, clk, rst, outp_south12, outp_east12, result12);
   
   //no direct inputs
   //second row
   block P5 (outp_south1, outp_east4, clk, rst, outp_south5, outp_east5, result5);
   block P6 (outp_south2, outp_east5, clk, rst, outp_south6, outp_east6, result6);
   block P7 (outp_south3, outp_east6, clk, rst, outp_south7, outp_east7, result7);
   //third row
   block P9 (outp_south5, outp_east8, clk, rst, outp_south9, outp_east9, result9);
   block P10 (outp_south6, outp_east9, clk, rst, outp_south10, outp_east10, result10);
   block P11 (outp_south7, outp_east10, clk, rst, outp_south11, outp_east11, result11);
   //fourth row
   block P13 (outp_south9, outp_east12, clk, rst, outp_south13, outp_east13, result13);
   block P14 (outp_south10, outp_east13, clk, rst, outp_south14, outp_east14, result14);
   block P15 (outp_south11, outp_east14, clk, rst, outp_south15, outp_east15, result15);

endmodule

module inst_ctrl #(
    parameter           AXIS_DATABUS_WIDTH = 64,
    parameter           INST_OPCODE_BITS = 2,
    parameter           INPUT_FREQUENCY_BITS = 7,
    parameter           FIFO_DATA_WIDTH = 64,
    parameter           INST_N = 20,
    // Constrant
    parameter FREQUENCY_BITS = $clog2(FIFO_DATA_WIDTH/AXIS_DATABUS_WIDTH)+INPUT_FREQUENCY_BITS
) (
    input clk, reset_n,

    input [AXIS_DATABUS_WIDTH-1:0] din_i,
    input din_valid_i,
    output reg din_ready_o,

    input fifo_a_full_i,
    output reg [FIFO_DATA_WIDTH-1:0] fifo_a_data_o,
    output reg fifo_a_write_enable_o,

    input fifo_b_full_i,
    output reg [FIFO_DATA_WIDTH-1:0] fifo_b_data_o,
    output reg fifo_b_write_enable_o,

    input sa_available_i, 
    output reg [63:0] sa_inst,
    output reg sa_run_o
);
    // State
    localparam INST_DECODE = 2'b00;
    localparam SA_RUN = 2'b01;
    localparam LOAD_FIFOA = 2'b10;
    localparam LOAD_FIFOB = 2'b11;

    // Opcodes
    localparam OP_LOAD_FIFOA = 2'b00;
    localparam OP_LOAD_FIFOB = 2'b01;
    localparam OP_SA_RUN = 2'b10;
    localparam OP_SA_ADD_RUN = 2'b11;

    // Wire
    wire [INST_OPCODE_BITS-1:0] input_inst_opcode;
    assign input_inst_opcode = din_i[INST_OPCODE_BITS-1:0];
    wire [FREQUENCY_BITS-1:0] input_inst_freq;
    assign input_inst_freq = din_i[FREQUENCY_BITS+INST_OPCODE_BITS-1:INST_OPCODE_BITS];

    // Registers
    reg [1:0] state, state_next;
    reg [63:0] inst, inst_next;
    reg [FREQUENCY_BITS-1:0] data_count, data_count_next;

    always @(posedge clk or negedge reset_n) begin
        if (reset_n == 1'b0) begin
            state <= 0;
            inst <= 0;
            data_count <= 0;
        end
        else begin
            state <= state_next;
            inst <= inst_next;
            data_count <= data_count_next;
        end
    end

    // State Transaction
    always @(*) begin
        case(state)
            INST_DECODE: begin
                if (din_valid_i) begin
                    if (input_inst_freq != 0) begin
                        case(input_inst_opcode)
                            OP_LOAD_FIFOA: state_next = LOAD_FIFOA;
                            OP_LOAD_FIFOB: state_next = LOAD_FIFOB;
                            OP_SA_RUN: state_next = SA_RUN;
                            OP_SA_ADD_RUN: state_next = SA_RUN;
                            default: state_next = 2'bxx;
                        endcase
                    end
                    else if (input_inst_freq == 0) state_next = INST_DECODE;
                    else state_next = 2'bxx;
                end
                else if (~din_valid_i) state_next = INST_DECODE;
                else state_next = 2'bxx;
            end
            SA_RUN: begin
                if (sa_available_i) state_next = INST_DECODE;
                else if (sa_available_i) state_next = SA_RUN;
                else state_next = 2'bxx;
            end
            LOAD_FIFOA, LOAD_FIFOB: begin
                if (din_valid_i) begin
                    if (data_count == 0) state_next = INST_DECODE;
                    else if (data_count != 0) state_next = state;
                    else state_next = 2'bxx;
                end
                else if (~din_valid_i) state_next = state;
                else state_next = 2'bxx;
            end
            default: state_next = 2'bxx;
        endcase
    end

    // State Operation
    always @(*) begin
        case(state)
            INST_DECODE: begin
                if (din_valid_i) begin
                    inst_next = din_i;
                    data_count_next = input_inst_freq-1;
                end
                else if (~din_valid_i) begin
                    inst_next = 0;
                    data_count_next = 0;
                end
                else begin
                    inst_next = 64'bx;
                    data_count_next = {FREQUENCY_BITS{1'bx}};
                end
            end
            SA_RUN: begin
                inst_next = inst;
                data_count_next = data_count;
            end
            LOAD_FIFOA, LOAD_FIFOB: begin
                inst_next = inst;
                data_count_next = (din_valid_i) ? data_count-1 : data_count;
            end
            default: begin
                inst_next = 64'bx;
                data_count_next = {FREQUENCY_BITS{1'bx}};
            end
        endcase
    end

    // State Output
    always @(*) begin
        case(state)
            INST_DECODE: begin
                din_ready_o = 1'b1;
                fifo_a_data_o = {FIFO_DATA_WIDTH{1'b0}};
                fifo_a_write_enable_o = 1'b0;
                fifo_b_data_o = {FIFO_DATA_WIDTH{1'b0}};
                fifo_b_write_enable_o = 1'b0;
                sa_inst = 64'b0;
                sa_run_o = 1'b0;
            end
            SA_RUN: begin
                din_ready_o = 1'b0;
                fifo_a_data_o = {FIFO_DATA_WIDTH{1'b0}};
                fifo_a_write_enable_o = 1'b0;
                fifo_b_data_o = {FIFO_DATA_WIDTH{1'b0}};
                fifo_b_write_enable_o = 1'b0;
                sa_inst = inst;
                sa_run_o = 1'b1;
            end
            LOAD_FIFOA: begin
                din_ready_o = din_valid_i;
                fifo_a_data_o = din_i;
                fifo_a_write_enable_o = din_valid_i;
                fifo_b_data_o = {FIFO_DATA_WIDTH{1'b0}};
                fifo_b_write_enable_o = 1'b0;
                sa_inst = 64'b0;
                sa_run_o = 1'b0;
            end
            LOAD_FIFOB: begin
                din_ready_o = din_valid_i;
                fifo_a_data_o = {FIFO_DATA_WIDTH{1'b0}};
                fifo_a_write_enable_o = 1'b0;
                fifo_b_data_o = din_i;
                fifo_b_write_enable_o = din_valid_i;
                sa_inst = 64'b0;
                sa_run_o = 1'b0;
            end
            default: begin
                din_ready_o = 1'bx;
                fifo_a_data_o = {FIFO_DATA_WIDTH{1'bx}};
                fifo_a_write_enable_o = 1'bx;
                fifo_b_data_o = {FIFO_DATA_WIDTH{1'bx}};
                fifo_b_write_enable_o = 1'bx;
                sa_inst = 64'bx;
                sa_run_o = 1'bx;
            end
        endcase
    end

endmodule

module sa_ctrl #(
    // parameter SA_LATENCY = 4,
    parameter PE_DATA_BITWIDTH = 32,
    parameter PE_NUMOFDATA = 16,
    parameter INPUT_FREQUENCY_BITS = 7,
    parameter INPUT_FREQUENCY_START = 2,
    parameter INPUT_FREQUENCY_END = 8,
    parameter INPUT_LATENCY_BITS = 7,
    parameter INPUT_LATENCY_START = 9,
    parameter INPUT_LATENCY_END = 15
) (
    input clk, reset_n,
    
    input sa_run_i,
    input [63:0] sa_inst_i,
    output reg sa_abfifo_read_new_entry_o,
    
    input [PE_DATA_BITWIDTH*PE_NUMOFDATA-1:0] sa_output_i,
    //input sa_done_i,
    output reg sa_rst,
    output reg sa_available_o,

    output reg [PE_DATA_BITWIDTH*PE_NUMOFDATA:0] fifo_data_o,
    output reg fifo_write_enable_o
);
    // States
    localparam IDLE = 3'b000;
    localparam FIFO_LATENCY = 3'b001;
    localparam LATENCY_WAIT = 3'b010;
    localparam DATA_OUT = 3'b011;
    localparam RESULT_CYCLE = 3'b100;

    // Wire
    wire [INPUT_FREQUENCY_BITS-1:0] inst_freq;
    assign inst_freq = sa_inst_i[INPUT_FREQUENCY_END:INPUT_FREQUENCY_START];
    wire [INPUT_LATENCY_BITS-1:0] inst_lat;
    assign inst_lat = sa_inst_i[INPUT_LATENCY_END:INPUT_LATENCY_START];

    // Registers
    reg [2:0] state, state_next;
    reg [INPUT_LATENCY_BITS-1:0] lat_count, lat_count_next;
    reg [INPUT_FREQUENCY_BITS-1:0] proc_count, proc_count_next;

    always @(posedge clk or negedge reset_n) begin
        if (reset_n == 1'b0) begin
            state <= 0;
            lat_count <= 0;
            proc_count <= 0;
        end
        else begin
            state <= state_next;
            lat_count <= lat_count_next;
            proc_count <= proc_count_next;
        end
    end

    // State Transition
    always @(*) begin
        case(state)
            IDLE: begin
                if (sa_run_i) state_next = FIFO_LATENCY;
                else if (~sa_run_i) state_next = IDLE;
                else state_next = 3'bxx;
            end
            FIFO_LATENCY: state_next = LATENCY_WAIT;
            LATENCY_WAIT: begin
                if (lat_count == 0) begin
                    if (proc_count == 0) state_next = RESULT_CYCLE;
                    else if (proc_count != 0) state_next = DATA_OUT;
                    else state_next = 3'bxx;
                end
                else if (lat_count != 0) state_next = LATENCY_WAIT;
                else state_next = 3'bxx;
            end
            DATA_OUT: begin
                if (proc_count == 0) state_next = RESULT_CYCLE;
                else if (proc_count != 0) state_next = DATA_OUT;
                else state_next = 3'bxx;
            end
            RESULT_CYCLE: state_next = IDLE;
            default: state_next = 3'bxx;
        endcase
    end

    // State Operation
    always @(*) begin
        case(state)
            IDLE: begin
                lat_count_next = inst_lat;
                proc_count_next = inst_freq;
            end
            FIFO_LATENCY: begin
                lat_count_next = lat_count;
                proc_count_next = proc_count;
            end
            LATENCY_WAIT: begin
                lat_count_next = lat_count-1;
                proc_count_next = proc_count-1;
            end
            DATA_OUT: begin
                lat_count_next = 0;
                proc_count_next = proc_count-1;
            end
            RESULT_CYCLE: begin
                lat_count_next = 0;
                proc_count_next = 0;
            end
            default: begin
                lat_count_next = {INPUT_LATENCY_BITS{1'bx}};
                proc_count_next = {INPUT_FREQUENCY_BITS{1'bx}};
            end
        endcase
    end

    // State Output
    always @(*) begin
        case(state)
            IDLE: begin
                fifo_data_o = 0;
                sa_abfifo_read_new_entry_o = 1'b0;
                sa_available_o = 1'b1;
                sa_rst = 1'b1;
                fifo_write_enable_o = 1'b0;
            end
            FIFO_LATENCY: begin
                fifo_data_o = 0;
                sa_abfifo_read_new_entry_o = 1'b1;
                sa_available_o = 1'b0;
                sa_rst = 1'b0;
                fifo_write_enable_o = 1'b0;
            end
            LATENCY_WAIT: begin
                fifo_data_o = 0;
                sa_abfifo_read_new_entry_o = (proc_count > 1)? 1'b1 : 1'b0;
                sa_available_o = 1'b0;
                sa_rst = 1'b0;
                fifo_write_enable_o = 1'b0;
            end
            DATA_OUT: begin
                fifo_data_o = {1'b0, sa_output_i};
                sa_abfifo_read_new_entry_o = (proc_count > 1)? 1'b1 : 1'b0;
                sa_available_o = 1'b0;
                sa_rst = 1'b0;
                fifo_write_enable_o = 1'b1;
            end
            RESULT_CYCLE: begin
                fifo_data_o = {1'b1, sa_output_i};
                sa_abfifo_read_new_entry_o = 1'b0;
                sa_available_o = 1'b0;
                sa_rst = 1'b0;
                fifo_write_enable_o = 1'b1;
            end
            default: begin
                fifo_data_o = {(PE_DATA_BITWIDTH*PE_NUMOFDATA){1'bx}};
                sa_abfifo_read_new_entry_o = 1'bx;
                sa_available_o = 1'bx;
                sa_rst = 1'bx;
                fifo_write_enable_o = 1'bx;
            end
        endcase
    end
endmodule

module data_splitter #(
    parameter OUT_DATABUS_WIDTH = 64,
    parameter SA_DATA_BITWIDTH = 512,
    parameter LAST_INCLUDE = 1
) (
    input clk, reset_n,
    
    input [SA_DATA_BITWIDTH+LAST_INCLUDE-1:0] fifo_data_i,
    input fifo_dout_valid_i,
    output reg fifo_read_new_entry_o,

    input buf_full_i,
    output reg [OUT_DATABUS_WIDTH+LAST_INCLUDE-1:0] buf_data_o,
    output reg buf_we_o
);
    // Constant
    localparam COUNTING = SA_DATA_BITWIDTH/OUT_DATABUS_WIDTH;
    localparam COUNTER_BITWIDTH = $clog2(COUNTING);
    localparam COUNTER_LAST_IDX = COUNTING-1;

    // States
    localparam IDLE = 1'b0;
    localparam SPLIT = 1'b1;

    // Registers
    reg state, state_next;
    reg [COUNTER_BITWIDTH-1:0] spl_count, spl_count_next;
    reg [SA_DATA_BITWIDTH:0] data, data_next;

    always @(posedge clk or negedge reset_n) begin
        if (reset_n == 1'b0) begin
            state <= 0;
            spl_count <= 0;
            data <= 0;
        end
        else begin
            state <= state_next;
            spl_count <= spl_count_next;
            data <= data_next;
        end
    end

    wire [OUT_DATABUS_WIDTH-1:0] split_data [0:7];
    assign split_data[0] = data[63:0];
    assign split_data[1] = data[127:64];
    assign split_data[2] = data[191:128];
    assign split_data[3] = data[255:192];
    assign split_data[4] = data[319:256];
    assign split_data[5] = data[383:320];
    assign split_data[6] = data[447:384];
    assign split_data[7] = data[511:448];

    // State Transation
    always @(*) begin
        case(state)
            IDLE: begin
                if (fifo_dout_valid_i) begin
                    if (~buf_full_i) state_next = SPLIT;
                    else if (buf_full_i) state_next = IDLE;
                    else state_next = 1'bx;
                end
                else if (~fifo_dout_valid_i) state_next = IDLE;
                else state_next = 1'bx;
            end
            SPLIT: begin
                if (~buf_full_i) begin
                    if (spl_count == COUNTER_LAST_IDX) state_next = IDLE;
                    else if (spl_count != COUNTER_LAST_IDX) state_next = SPLIT;
                    else state_next = 1'bx;
                end
                else if (buf_full_i) state_next = SPLIT;
                else state_next = 1'bx;
            end
            default: state_next = 1'bx;
        endcase
    end

    // State Operation
    always @(*) begin
        case(state)
            IDLE: begin
                spl_count_next = 0;
                data_next = (fifo_dout_valid_i)? fifo_data_i : 0;
            end
            SPLIT: begin
                spl_count_next = (buf_full_i)? spl_count : spl_count+1;
                data_next = data;
            end
            default: begin
                spl_count_next = {COUNTER_BITWIDTH{1'bx}};
                data_next = {SA_DATA_BITWIDTH{1'bx}};
            end
        endcase 
    end

    // State Output
    always @(*) begin
        case(state)
            IDLE: begin
                fifo_read_new_entry_o = !fifo_dout_valid_i;
                buf_data_o = {(OUT_DATABUS_WIDTH+LAST_INCLUDE){1'b0}};
                buf_we_o = 1'b0;
            end
            SPLIT: begin
                fifo_read_new_entry_o = (spl_count == COUNTER_LAST_IDX)? 1'b1 : 1'b0;
                buf_data_o = 
                    {((spl_count == COUNTER_LAST_IDX)? data[512] : 1'b0), split_data[spl_count]};
                buf_we_o = 1'b1;
            end
            default: begin
                fifo_read_new_entry_o = 1'bx;
                buf_data_o = {(OUT_DATABUS_WIDTH+LAST_INCLUDE){1'bx}};
                buf_we_o = 1'bx;
            end
        endcase 
    end
endmodule

module just_register #(
    parameter DATA_WIDTH = 64
) (
    input clk, reset_n,
    input en,
    input [DATA_WIDTH-1:0] din_i,
    output wire [DATA_WIDTH-1:0] dout_o
);
    reg [DATA_WIDTH-1:0] register;
    always @(posedge clk or negedge reset_n) begin
        if (reset_n == 1'b0) begin
            register <= 0;
        end
        else begin
            if (en) register <= din_i;
            else register <= 0;
        end
    end

    assign dout_o = register;
endmodule

module input_data_split #(
    parameter IN_DATA_WIDTH = 64,
    parameter OUT_DATA_WIDTH = 32
) (
    input clk, reset_n,
    input fifo_read_new_entry_i,
    input [IN_DATA_WIDTH-1:0] din_i,
    output reg fifo_read_new_entry_o,
    output reg [OUT_DATA_WIDTH-1:0] dout_o
);
    // State
    localparam IDLE = 2'b00;
    localparam LOWER_PASS = 2'b01;
    localparam UPPER_PASS = 2'b10;

    // Register
    reg [1:0] state, state_next;
    reg [OUT_DATA_WIDTH-1:0] register, register_next;

    always @(posedge clk or negedge reset_n) begin
        if (reset_n == 1'b0) begin
            state <= 0;
            register <= 0;
        end
        else begin
            state <= state_next;
            register <= register_next;
        end
    end

    // State Transition
    always @(*) begin
        case(state)
            IDLE: begin
                if (fifo_read_new_entry_i) state_next = LOWER_PASS;
                else if (~fifo_read_new_entry_i) state_next = IDLE;
                else state_next = 2'bxx;
            end
            LOWER_PASS: begin
                if (fifo_read_new_entry_i) state_next = UPPER_PASS;
                else if (~fifo_read_new_entry_i) state_next = IDLE;
                else state_next = 2'bxx;
            end
            UPPER_PASS: begin
                if (fifo_read_new_entry_i) state_next = LOWER_PASS;
                else if (~fifo_read_new_entry_i) state_next = IDLE;
                else state_next = 2'bxx;
            end
            default: state_next = 2'bxx;
        endcase
    end

    // State Operation
    always @(*) begin
        case(state)
            IDLE: begin
                register_next = register;
            end
            LOWER_PASS: begin
                register_next = din_i[63:32];
            end
            UPPER_PASS: begin
                register_next = register;
            end
            default: begin
                register_next = {OUT_DATA_WIDTH{1'bx}};
            end
        endcase
    end

    // State Output
    always @(*) begin
        case(state)
            IDLE: begin
                dout_o = 0;
                fifo_read_new_entry_o = fifo_read_new_entry_i;
            end
            LOWER_PASS: begin
                dout_o = din_i[31:0];
                fifo_read_new_entry_o = 1'b0;
            end
            UPPER_PASS: begin
                dout_o = register;
                fifo_read_new_entry_o = fifo_read_new_entry_i;
            end
            default: begin
                dout_o = {OUT_DATA_WIDTH{1'bx}};
                fifo_read_new_entry_o = 1'bx;
            end
        endcase
    end

endmodule

module input_data_split_64bit #(
    parameter IN_DATA_WIDTH = 64,
    parameter OUT_DATA_WIDTH = 32
) (
    input clk, reset_n,
    input fifo_read_new_entry_i,
    input [IN_DATA_WIDTH-1:0] din_i,
    output reg fifo_read_new_entry_o,
    output reg [OUT_DATA_WIDTH-1:0] dout_o
);
    // State
    localparam IDLE = 2'b00;
    localparam REG_STORE = 2'b01;
    localparam LOWER_PASS = 2'b10;
    localparam UPPER_PASS = 2'b11;

    // Register
    reg [1:0] state, state_next;
    reg [IN_DATA_WIDTH-1:0] register, register_next;

    always @(posedge clk or negedge reset_n) begin
        if (reset_n == 1'b0) begin
            state <= 0;
            register <= 0;
        end
        else begin
            state <= state_next;
            register <= register_next;
        end
    end

    // State Transition
    always @(*) begin
        case(state)
            IDLE: begin
                if (fifo_read_new_entry_i) state_next = REG_STORE;
                else if (~fifo_read_new_entry_i) state_next = IDLE;
                else state_next = 2'bxx;
            end
            REG_STORE: state_next = LOWER_PASS;
            LOWER_PASS: begin
                if (fifo_read_new_entry_i) state_next = UPPER_PASS;
                else if (~fifo_read_new_entry_i) state_next = IDLE;
                else state_next = 2'bxx;
            end
            UPPER_PASS: begin
                if (fifo_read_new_entry_i) state_next = LOWER_PASS;
                else if (~fifo_read_new_entry_i) state_next = IDLE;
                else state_next = 2'bxx;
            end
            default: state_next = 2'bxx;
        endcase
    end

    // State Operation
    always @(*) begin
        case(state)
            IDLE: begin
                register_next = register;
            end
            REG_STORE: begin
                register_next = din_i;
            end
            LOWER_PASS: begin
                register_next = register;
            end
            UPPER_PASS: begin
                register_next = din_i;
            end
            default: begin
                register_next = {OUT_DATA_WIDTH{1'bx}};
            end
        endcase
    end

    // State Output
    always @(*) begin
        case(state)
            IDLE: begin
                dout_o = 0;
                fifo_read_new_entry_o = fifo_read_new_entry_i;
            end
            REG_STORE: begin
                dout_o = 0;
                fifo_read_new_entry_o = 1'b0;
            end
            LOWER_PASS: begin
                dout_o = register[31:0];
                fifo_read_new_entry_o = 1'b0;
            end
            UPPER_PASS: begin
                dout_o = register[63:32];
                fifo_read_new_entry_o = fifo_read_new_entry_i;
            end
            default: begin
                dout_o = {OUT_DATA_WIDTH{1'bx}};
                fifo_read_new_entry_o = 1'bx;
            end
        endcase
    end

endmodule

module axis_dma_processor #(
    parameter           AXIS_DATA_WIDTH = 64,
    parameter           KEEP_WIDTH = AXIS_DATA_WIDTH/8,
    parameter           AXIS_SLAVE_BUFFERS = 16,
    parameter           AXIS_MASTER_BUFFERS = 16,
    parameter           INST_OPCODE_BITS = 2,
    parameter           INPUT_FREQUENCY_BITS = 7,
    parameter           INPUT_LATENCY_BITS = 7,
    parameter           INST_N = 20,
    parameter           SA_FIFO_WIDTH = 64,
    parameter           SA_FIFO_ENTRIES = 128,
    parameter           SA_LATENCY = 4,
    parameter           PE_OUTPUT_DATA_WIDTH = 16,
    parameter           PE_OUTPUTS = 32,
    parameter           OUT_FIFO_ENTRIES = 128
) (
    input               clk, reset_n,
    
    // AXI4-Stream Slave 0 Interface (SAXIS)
    input [AXIS_DATA_WIDTH-1:0]        s00_axis_tdata,
    input [KEEP_WIDTH-1:0]        s00_axis_tkeep,
    input               s00_axis_tlast,
    input               s00_axis_tvalid,
    output wire         s00_axis_tready,

    // AXI4-Stream Master 0 Interface (MAXIS)
    output wire [AXIS_DATA_WIDTH-1:0]   m00_axis_tdata,
    output wire [KEEP_WIDTH-1:0]   m00_axis_tkeep,
    output wire         m00_axis_tlast,
    output wire         m00_axis_tvalid,
    input               m00_axis_tready
);
    // Modules
    // 모든 wire 명칭은 output 기준

        // AXI4-Stream Slave Buffering (ASSB)
    wire assb_full; assign s00_axis_tready = ~assb_full;
    wire [AXIS_DATA_WIDTH-1:0] assb_dout;
    wire assb_ready;
    wire ictrl_din_ready;

    buffering #(.DATA_WIDTH(AXIS_DATA_WIDTH), .AXIS_BUFFERS(AXIS_SLAVE_BUFFERS)) 
        AXIS_BUF0_SLAVE(.clk(clk), .reset_n(reset_n),
                        .write_enable_i(s00_axis_tvalid), .din_i(s00_axis_tdata), .full_o(assb_full),
                        .read_next_i(ictrl_din_ready), .dout_o(assb_dout), .ready_o(assb_ready));
    
    wire [PE_OUTPUT_DATA_WIDTH*PE_OUTPUTS:0] sactrl_fifo_dout;
    wire sactrl_fifo_we;

        // Systolic Array Controller (SAC)
        wire fifo_a_full, fifo_b_full;
        wire [SA_FIFO_WIDTH-1:0] fifo_a_din, fifo_b_din;
        wire [SA_FIFO_WIDTH-1:0] fifo_a_dout, fifo_b_dout;
        wire [31:0] ids_a_dout, ids_b_dout;
        wire fifo_a_write_enable, fifo_b_write_enable;
        wire fifo_a_valid, fifo_b_valid;
        wire [63:0] sa_inst;
        wire sa_run, sa_rst, sa_available;
        //wire sa_done;
        wire abfifo_read_new_entry, afifo_read_new_entry, bfifo_read_new_entry;
        wire [PE_OUTPUT_DATA_WIDTH*PE_OUTPUTS-1:0] sa_output;

            // Instruction Controller (ICTRL)
        (* keep_hierarchy = "yes" *)
        inst_ctrl #(.AXIS_DATABUS_WIDTH(AXIS_DATA_WIDTH), .INST_OPCODE_BITS(INST_OPCODE_BITS), 
                    .INPUT_FREQUENCY_BITS(INPUT_FREQUENCY_BITS), .FIFO_DATA_WIDTH(SA_FIFO_WIDTH), .INST_N(INST_N)) 
            SAC_INST_CTRL (.clk(clk), .reset_n(reset_n),
                        .din_i(assb_dout), .din_valid_i(assb_ready), .din_ready_o(ictrl_din_ready),
                        .fifo_a_full_i(fifo_a_full), .fifo_a_data_o(fifo_a_din), .fifo_a_write_enable_o(fifo_a_write_enable),
                        .fifo_b_full_i(fifo_b_full), .fifo_b_data_o(fifo_b_din), .fifo_b_write_enable_o(fifo_b_write_enable), 
                        .sa_available_i(sa_available), .sa_inst(sa_inst), .sa_run_o(sa_run));

            // FIFO A (AFIFO)
        (* keep_hierarchy = "yes" *)
        FIFO #(.ENTRIES(SA_FIFO_ENTRIES), .DATA_WIDTH(SA_FIFO_WIDTH)) 
            SAC_FIFO_A (.clk(clk), .reset_n(reset_n),
                        .fifo_full_o(fifo_a_full),
                        .read_new_entry_i(afifo_read_new_entry),
                        .write_enable_i(fifo_a_write_enable),
                        .data_i(fifo_a_din),
                        .data_o(fifo_a_dout),
                        .dout_valid_o(fifo_a_valid));
        /*
        // 타이밍 문제 해결용..
        (* keep_hierarchy = "yes" *)
        just_register #(.DATA_WIDTH(SA_FIFO_WIDTH))
            SAC_FF_OUT_FIFO_A (.clk(clk), .reset_n(reset_n), .en(fifo_a_valid), .din_i(fifo_a_dout), .dout_o(ff_a_dout));
        */
        // 타이밍 문제 해결용..
        (* keep_hierarchy = "yes" *)
        input_data_split_64bit #(.IN_DATA_WIDTH(64), .OUT_DATA_WIDTH(32))
            SAC_FF_OUT_FIFO_A (.clk(clk), .reset_n(reset_n), 
                               .fifo_read_new_entry_i(abfifo_read_new_entry), 
                               .fifo_read_new_entry_o(afifo_read_new_entry), 
                               .din_i(fifo_a_dout), .dout_o(ids_a_dout));

            // FIFO B (BFIFO)
        (* keep_hierarchy = "yes" *)
        FIFO #(.ENTRIES(SA_FIFO_ENTRIES), .DATA_WIDTH(SA_FIFO_WIDTH)) 
            SAC_FIFO_B (.clk(clk), .reset_n(reset_n),
                        .fifo_full_o(fifo_b_full),
                        .read_new_entry_i(bfifo_read_new_entry),
                        .write_enable_i(fifo_b_write_enable),
                        .data_i(fifo_b_din),
                        .data_o(fifo_b_dout),
                        .dout_valid_o(fifo_b_valid));
        /*
        // 타이밍 문제 해결용 2..
        (* keep_hierarchy = "yes" *)
        just_register #(.DATA_WIDTH(SA_FIFO_WIDTH))
            SAC_FF_OUT_FIFO_B (.clk(clk), .reset_n(reset_n), .en(fifo_b_valid), .din_i(fifo_b_dout), .dout_o(ff_b_dout));
        */
        // 타이밍 문제 해결용..
        (* keep_hierarchy = "yes" *)
        input_data_split_64bit #(.IN_DATA_WIDTH(64), .OUT_DATA_WIDTH(32))
            SAC_FF_OUT_FIFO_B (.clk(clk), .reset_n(reset_n), 
                               .fifo_read_new_entry_i(abfifo_read_new_entry), 
                               .fifo_read_new_entry_o(bfifo_read_new_entry), 
                               .din_i(fifo_b_dout), .dout_o(ids_b_dout));

            // Systolic Array (SA)
        (* keep_hierarchy = "yes" *)
        systolic_array SAC_SA(
                .inp_west0(ids_a_dout[7:0]), .inp_west4(ids_a_dout[15:8]), .inp_west8(ids_a_dout[23:16]), .inp_west12(ids_a_dout[31:24]),
                .inp_north0(ids_b_dout[7:0]), .inp_north1(ids_b_dout[15:8]), .inp_north2(ids_b_dout[23:16]), .inp_north3(ids_b_dout[31:24]),
                .result0(sa_output[31:0]), .result1(sa_output[63:32]), .result2(sa_output[95:64]), .result3(sa_output[127:96]), 
                .result4(sa_output[159:128]), .result5(sa_output[191:160]), .result6(sa_output[223:192]), .result7(sa_output[255:224]), 
                .result8(sa_output[287:256]), .result9(sa_output[319:288]), .result10(sa_output[351:320]), .result11(sa_output[383:352]), 
                .result12(sa_output[415:384]), .result13(sa_output[447:416]), .result14(sa_output[479:448]), .result15(sa_output[511:480]),
                .clk(clk), .rst(sa_rst)/*, .done(sa_done)*/);

            // Systolic Array Controller (Output Control, SACTRL), FF 때문에 레이턴시 +1
        (* keep_hierarchy = "yes" *)
        sa_ctrl #(/*.SA_LATENCY(SA_LATENCY+1),*/
                    .PE_DATA_BITWIDTH(PE_OUTPUT_DATA_WIDTH), .PE_NUMOFDATA(PE_OUTPUTS),
                    .INPUT_FREQUENCY_BITS(INPUT_FREQUENCY_BITS), .INPUT_FREQUENCY_START(INST_OPCODE_BITS), .INPUT_FREQUENCY_END(INPUT_FREQUENCY_BITS+INST_OPCODE_BITS-1),
                    .INPUT_LATENCY_BITS(INPUT_LATENCY_BITS), 
                    .INPUT_LATENCY_START(INPUT_FREQUENCY_BITS+INST_OPCODE_BITS), 
                    .INPUT_LATENCY_END(INPUT_LATENCY_BITS+INPUT_FREQUENCY_BITS+INST_OPCODE_BITS-1))
            SAC_SA_CTRL (.clk(clk), .reset_n(reset_n),
                         .sa_run_i(sa_run), .sa_inst_i(sa_inst), .sa_abfifo_read_new_entry_o(abfifo_read_new_entry),
                         .sa_output_i(sa_output), /*.sa_done_i(sa_done),*/ .sa_rst(sa_rst), .sa_available_o(sa_available),
                         .fifo_data_o(sactrl_fifo_dout), .fifo_write_enable_o(sactrl_fifo_we));
    
    wire [PE_OUTPUT_DATA_WIDTH*PE_OUTPUTS:0] ofifo_dout;
    wire ofifo_dout_valid, ofifo_empty;
    wire ods_read_new_entry;

        // Output FIFO (OFIFO)
    (* keep_hierarchy = "yes" *)
    FIFO #(.ENTRIES(OUT_FIFO_ENTRIES), .DATA_WIDTH(PE_OUTPUT_DATA_WIDTH*PE_OUTPUTS+1)) 
        OUT_FIFO (.clk(clk), .reset_n(reset_n),
                    .fifo_empty_o(ofifo_empty),
                    .read_new_entry_i(ods_read_new_entry),
                    .write_enable_i(sactrl_fifo_we),
                    .data_i(sactrl_fifo_dout),
                    .data_o(ofifo_dout),
                    .dout_valid_o(ofifo_dout_valid));

    wire [AXIS_DATA_WIDTH:0] ods_dout, asmb_dout;
    wire ods_buf_we;
    wire asmb_full;

        // Output Data Splitter (ODS)
    (* keep_hierarchy = "yes" *)
    data_splitter #(.OUT_DATABUS_WIDTH(AXIS_DATA_WIDTH), .SA_DATA_BITWIDTH(PE_OUTPUT_DATA_WIDTH*PE_OUTPUTS), .LAST_INCLUDE(1)) 
        OUT_DATA_SPLITTER(.clk(clk), .reset_n(reset_n),
                          .fifo_data_i(ofifo_dout), .fifo_dout_valid_i(ofifo_dout_valid), .fifo_read_new_entry_o(ods_read_new_entry),
                          .buf_full_i(asmb_full), .buf_data_o(ods_dout), .buf_we_o(ods_buf_we));

        // AXI4-Stream Master Buffering (ASMB)
    (* keep_hierarchy = "yes" *)
    buffering #(.DATA_WIDTH(AXIS_DATA_WIDTH+1), .AXIS_BUFFERS(AXIS_MASTER_BUFFERS)) 
        AXIS_BUF1_MASTER(.clk(clk), .reset_n(reset_n),
                        .write_enable_i(ods_buf_we), .din_i(ods_dout), .full_o(asmb_full),
                        .read_next_i(m00_axis_tready), .dout_o(asmb_dout), .ready_o(m00_axis_tvalid));
    
    assign m00_axis_tdata = asmb_dout[63:0];
    assign m00_axis_tkeep = 8'hFF;
    assign m00_axis_tlast = asmb_dout[64];

endmodule
