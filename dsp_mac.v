`timescale 1ns/1ps

// Baseline: Single-Cycle Unisolated 16x16 DSP MAC
module mac_baseline (
    input  wire               clk,
    input  wire               rst_n,
    input  wire               clr,
    input  wire               valid,
    input  wire signed [15:0] a,
    input  wire signed [15:0] b,
    output reg  signed [39:0] acc
);
    wire signed [15:0] mult_a   = a;
    wire signed [15:0] mult_b   = b;
    wire signed [31:0] prod     = mult_a * mult_b;
    wire signed [39:0] prod_ext = {{8{prod[31]}}, prod};

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)     acc <= 40'sd0;
        else if (clr)   acc <= 40'sd0;
        else if (valid) acc <= acc + prod_ext;
    end
endmodule

// Solution: 2-Stage Pipelined 16x16 DSP MAC with Operand Isolation & Zero-Detect Gating
// Splits critical path (Mult | Add) and freezes multiplier switching on idle/zero cycles
module mac_opt_pipelined (
    input  wire               clk,
    input  wire               rst_n,
    input  wire               clr,
    input  wire               valid,
    input  wire signed [15:0] a,
    input  wire signed [15:0] b,
    output reg  signed [39:0] acc
);
    // Stage 1: Operand-isolation registers
    wire active_in = (!clr) && valid && (a != 16'sd0) && (b != 16'sd0);

    reg  signed [15:0] a_iso, b_iso;
    reg                active_s1, clr_s1;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            a_iso     <= 16'sd0;
            b_iso     <= 16'sd0;
            active_s1 <= 1'b0;
            clr_s1    <= 1'b0;
        end else begin
            clr_s1    <= clr;
            active_s1 <= active_in;
            if (active_in) begin
                a_iso <= a;
                b_iso <= b;
            end
        end
    end

    // Stage 2: Dedicated 16x16 Multiplier stage
    wire signed [31:0] prod_s1 = a_iso * b_iso;
    reg  signed [31:0] prod_reg;
    reg                active_s2, clr_s2;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            prod_reg  <= 32'sd0;
            active_s2 <= 1'b0;
            clr_s2    <= 1'b0;
        end else begin
            clr_s2    <= clr_s1;
            active_s2 <= active_s1;
            if (active_s1)
                prod_reg <= prod_s1;
        end
    end

    // Stage 3: Dedicated 40-bit Accumulator stage
    wire signed [39:0] prod_reg_ext = {{8{prod_reg[31]}}, prod_reg};

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)       acc <= 40'sd0;
        else if (clr_s2)  acc <= 40'sd0;
        else if (active_s2) acc <= acc + prod_reg_ext;
    end
endmodule