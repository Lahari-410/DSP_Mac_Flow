`timescale 1ns/1ps

module tb_dsp_mac;
    reg                clk, rst_n, clr, valid;
    reg                pwr_window;
    reg  signed [15:0] a, b;
    wire signed [39:0] acc_base, acc_opt;

    mac_baseline      u_base (.clk(clk), .rst_n(rst_n), .clr(clr), .valid(valid), .a(a), .b(b), .acc(acc_base));
    mac_opt_pipelined u_opt  (.clk(clk), .rst_n(rst_n), .clr(clr), .valid(valid), .a(a), .b(b), .acc(acc_opt));

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // 2-cycle reference delay line for cycle-accurate pipeline checking
    reg signed [39:0] base_d1, base_d2;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            base_d1 <= 40'sd0;
            base_d2 <= 40'sd0;
        end else begin
            base_d1 <= acc_base;
            base_d2 <= base_d1;
        end
    end

    // MATLAB Golden Co-Verification memories
    reg signed [15:0] fir_x        [0:63];
    reg signed [15:0] fir_h        [0:14];
    reg signed [39:0] fir_y_golden [0:63];

    integer seed = 32'h20261214;
    integer n, k, cyc, mode, r;
    integer fir_pass = 0, fir_fail = 0;
    integer stress_err = 0, active_cnt = 0;

    initial begin
        $dumpfile("dsp_mac.vcd");
        $dumpvars(0, tb_dsp_mac);

        $readmemh("fir_x.hex",        fir_x);
        $readmemh("fir_h.hex",        fir_h);
        $readmemh("fir_y_golden.hex", fir_y_golden);

        rst_n = 1'b0; clr = 1'b0; valid = 1'b0; pwr_window = 1'b0;
        a = 16'sd0; b = 16'sd0;
        #22 rst_n = 1'b1;

        // ============================================================
        // PHASE 1: MATLAB 15-Tap FIR Golden Co-Verification (64 samples)
        // ============================================================
        for (n = 0; n < 64; n = n + 1) begin
            @(negedge clk);
            clr = 1'b1; valid = 1'b0; a = 16'sd0; b = 16'sd0;

            for (k = 0; k < 15; k = k + 1) begin
                @(negedge clk);
                clr   = 1'b0;
                valid = 1'b1;
                a     = (n >= k) ? fir_x[n - k] : 16'sd0;
                b     = fir_h[k];
            end

            // Flush 2 pipeline stages so acc_opt matches acc_base
            @(negedge clk); clr = 1'b0; valid = 1'b0; a = 16'sd0; b = 16'sd0;
            @(negedge clk);
            @(negedge clk);

            if (acc_base === fir_y_golden[n] && acc_opt === fir_y_golden[n]) begin
                fir_pass = fir_pass + 1;
            end else begin
                $display("FIR MISMATCH sample %0d: base=%0d opt=%0d golden=%0d", n, acc_base, acc_opt, fir_y_golden[n]);
                fir_fail = fir_fail + 1;
            end
        end

        // Clear cleanly before Phase 2 power benchmark
        @(negedge clk); clr = 1'b1; valid = 1'b0; a = 16'sd0; b = 16'sd0;
        repeat (3) begin @(negedge clk); clr = 1'b0; end

        // ============================================================
        // PHASE 2: 5,000-Cycle Sparse DSP Workload (Power + Stress Test)
        // 55% idle (shared bus toggles), 20% sparse zero operand, 25% active
        // ============================================================
        pwr_window = 1'b1;
        for (cyc = 0; cyc < 5000; cyc = cyc + 1) begin
            @(negedge clk);
            r    = $random(seed) & 32'h7fffffff;
            mode = r % 100;

            if (cyc > 0 && (cyc % 200 == 0)) begin
                clr = 1'b1; valid = 1'b0;
                a = $random(seed); b = $random(seed);
            end else if (mode < 55) begin
                clr = 1'b0; valid = 1'b0;
                a = $random(seed); b = $random(seed);
            end else if (mode < 75) begin
                clr = 1'b0; valid = 1'b1;
                a = (mode < 65) ? 16'sd0 : $random(seed);
                b = (mode < 65) ? $random(seed) : 16'sd0;
            end else begin
                clr = 1'b0; valid = 1'b1;
                a = $random(seed); b = $random(seed);
                active_cnt = active_cnt + 1;
            end

            if (cyc >= 3 && (acc_opt !== base_d2)) begin
                $display("STRESS MISMATCH cyc=%0d: opt=%0d exp=%0d", cyc, acc_opt, base_d2);
                stress_err = stress_err + 1;
            end
        end

        repeat (3) begin
            @(negedge clk);
            clr = 1'b0; valid = 1'b0;
            if (acc_opt !== base_d2) stress_err = stress_err + 1;
        end
        pwr_window = 1'b0;

        $display("\n================ DSP MAC CO-VERIFICATION REPORT ================");
        $display("Phase 1 (MATLAB 15-Tap FIR) : %0d / 64 samples BIT-EXACT (Errors: %0d)", fir_pass, fir_fail);
        $display("Phase 2 (5,000-Cycle Stress): 5000 cycles (Active non-zero: %0d, Errors: %0d)", active_cnt, stress_err);
        $display("================================================================");
        $finish;
    end
endmodule