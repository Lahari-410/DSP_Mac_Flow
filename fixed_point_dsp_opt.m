%% Fixed-Point DSP Architecture Optimizer & Verilog Golden Reference Generator
% Pure base MATLAB (no toolboxes required)
clear; clc; close all;

%% 1. Multi-Tone Input Signal (512 samples)
N_samples = 512;
n_sig     = 0:(N_samples - 1);
x_float   = 0.50 * sin(2 * pi * 0.04 * n_sig) + 0.35 * sin(2 * pi * 0.35 * n_sig);

%% 2. 15-Tap Low-Pass FIR Filter (Hamming Windowed Sinc)
N_taps  = 15;
fc      = 0.15;
k       = -((N_taps - 1)/2) : ((N_taps - 1)/2);
h_ideal = sin(2 * pi * fc * k) ./ (pi * k);
h_ideal(k == 0) = 2 * fc;

win     = 0.54 - 0.46 * cos(2 * pi * (0:(N_taps - 1)) / (N_taps - 1));
h_float = (h_ideal .* win);
h_float = h_float / sum(h_float);

y_float = filter(h_float, 1, x_float);

%% 3. Bit-Width vs. SQNR & Multiplier Area Sweep (6-bit to 16-bit)
bit_widths   = [6, 8, 10, 12, 14, 16];
target_sqnr  = 55.0;
sqnr_results = zeros(size(bit_widths));
area_rel_pct = zeros(size(bit_widths));
opt_idx      = -1;

fprintf('\n================ FIXED-POINT HARDWARE BIT-WIDTH SWEEP ================\n');
fprintf('Bit-Width | SQNR (dB) | Rel. Mult Area (vs 16b) | Area Saved | Status\n');
fprintf('----------+-----------+-------------------------+------------+--------\n');

for idx = 1:length(bit_widths)
    B       = bit_widths(idx);
    scale   = 2^(B - 1);
    max_int =  2^(B - 1) - 1;
    min_int = -2^(B - 1);

    x_q = min(max(round(x_float * scale), min_int), max_int);
    h_q = min(max(round(h_float * scale), min_int), max_int);
    y_q = filter(h_q, 1, x_q) / (scale * scale);

    q_err             = y_float - y_q;
    sqnr_db           = 10 * log10(sum(y_float.^2) / sum(q_err.^2));
    area_pct          = (B / 16)^2 * 100;
    area_saved        = 100 - area_pct;
    sqnr_results(idx) = sqnr_db;
    area_rel_pct(idx) = area_pct;

    if sqnr_db >= target_sqnr
        status = 'PASS';
        if opt_idx == -1, opt_idx = idx; end
    else
        status = 'FAIL';
    end

    fprintf('  %2d-bit  |  %6.2f   |         %5.1f%%          |   %5.1f%%   | %s\n', ...
            B, sqnr_db, area_pct, area_saved, status);
end
fprintf('======================================================================\n');

if opt_idx == -1, opt_idx = length(bit_widths); end
B_opt = bit_widths(opt_idx);
fprintf('--> Optimal Fixed-Point Width : %d-bit (SQNR = %.2f dB, Mult Area Saved = %.1f%%)\n', ...
        B_opt, sqnr_results(opt_idx), 100 - area_rel_pct(opt_idx));

%% 4. Export 16-bit Golden Vectors (.hex) for Verilog RTL Co-Verification (64 samples)
scale16 = 2^15;
x_16    = min(max(round(x_float(1:64) * scale16), -32768), 32767);
h_16    = min(max(round(h_float * scale16),       -32768), 32767);
y_16    = filter(h_16, 1, x_16); % Exact integer MAC results

write_hex_file('fir_x.hex',        x_16, 16, 4);
write_hex_file('fir_h.hex',        h_16, 16, 4);
write_hex_file('fir_y_golden.hex', y_16, 40, 10); % 40-bit accumulator golden output
fprintf('--> Exported RTL vectors: fir_x.hex, fir_h.hex, fir_y_golden.hex\n\n');

%% 5. Save Pareto Trade-Off Chart
figure('Color', 'w', 'Position', [100, 100, 840, 400]);
subplot(1, 2, 1);
plot(bit_widths, sqnr_results, '-o', 'LineWidth', 2, 'MarkerSize', 7); hold on;
yline(target_sqnr, '--r', sprintf('Target (%.0f dB)', target_sqnr), 'LineWidth', 1.5);
plot(B_opt, sqnr_results(opt_idx), 'gs', 'MarkerSize', 12, 'LineWidth', 2);
grid on; xlabel('Datapath Bit-Width (bits)'); ylabel('SQNR (dB)');
title('Accuracy vs. Bit-Width');
legend('Fixed-Point FIR', 'Spec Limit', sprintf('Optimal (%d-bit)', B_opt), 'Location', 'southeast');

subplot(1, 2, 2);
bar(bit_widths, area_rel_pct, 0.55);
grid on; xlabel('Datapath Bit-Width (bits)'); ylabel('Relative Multiplier Area (%)');
title('Multiplier Area Scaling (\propto B^2)');
xticks(bit_widths);
saveas(gcf, 'fixed_point_pareto.png');

function write_hex_file(filename, data_vec, bits, hex_chars)
    fid = fopen(filename, 'w');
    modulus = 2^bits;
    for i = 1:length(data_vec)
        val_u = mod(data_vec(i), modulus);
        fprintf(fid, '%s\n', dec2hex(val_u, hex_chars));
    end
    fclose(fid);
end