VCD_FILE = "dsp_mac.vcd"

BASE_NETS = {"mult_a", "mult_b", "prod", "acc"}
OPT_NETS  = {"a_iso", "b_iso", "prod_s1", "prod_reg", "acc"}

def pad_bits(val: str, width: int) -> str:
    if len(val) >= width:
        return val[-width:]
    pad_char = val[0] if val[0] in ("x", "z", "X", "Z") else "0"
    return pad_char * (width - len(val)) + val

def count_flips(old_v: str, new_v: str) -> int:
    return sum(1 for o, n in zip(old_v, new_v) if o in ("0", "1") and n in ("0", "1") and o != n)

def profile_vcd(filename: str):
    scope_stack = []
    id_map = {}
    pwr_win_sym = None
    pwr_active = False
    prev_vals = {}
    toggles = {"u_base": {}, "u_opt": {}}
    in_defs = True

    with open(filename, "r") as f:
        for raw_line in f:
            line = raw_line.strip()
            if not line:
                continue

            if in_defs:
                if line.startswith("$scope"):
                    scope_stack.append(line.split()[2])
                elif line.startswith("$upscope"):
                    scope_stack.pop()
                elif line.startswith("$var"):
                    parts = line.split()
                    width, sym_id, sig = int(parts[2]), parts[3], parts[4]
                    if scope_stack == ["tb_dsp_mac"] and sig == "pwr_window":
                        pwr_win_sym = sym_id
                    elif len(scope_stack) >= 2:
                        mod = scope_stack[-1]
                        if (mod == "u_base" and sig in BASE_NETS) or \
                           (mod == "u_opt"  and sig in OPT_NETS):
                            id_map.setdefault(sym_id, []).append((mod, sig, width))
                            toggles[mod][sig] = 0
                elif line.startswith("$enddefinitions"):
                    in_defs = False
            else:
                if line.startswith("#") or line.startswith("$"):
                    continue
                if line[0] in ("0", "1", "x", "z", "X", "Z"):
                    val, sym_id = line[0], line[1:]
                    if sym_id == pwr_win_sym:
                        pwr_active = (val == "1")
                    if sym_id in id_map:
                        for mod, sig, _ in id_map[sym_id]:
                            key = (mod, sig)
                            if pwr_active and key in prev_vals:
                                toggles[mod][sig] += count_flips(prev_vals[key], val)
                            prev_vals[key] = val
                elif line[0] in ("b", "B"):
                    parts = line[1:].split()
                    if len(parts) == 2 and parts[1] in id_map:
                        raw_val, sym_id = parts[0], parts[1]
                        for mod, sig, width in id_map[sym_id]:
                            val = pad_bits(raw_val, width)
                            key = (mod, sig)
                            if pwr_active and key in prev_vals:
                                toggles[mod][sig] += count_flips(prev_vals[key], val)
                            prev_vals[key] = val

    base_total = sum(toggles["u_base"].values())
    opt_total  = sum(toggles["u_opt"].values())
    base_mult  = toggles["u_base"].get("mult_a", 0) + toggles["u_base"].get("mult_b", 0) + toggles["u_base"].get("prod", 0)
    opt_mult   = toggles["u_opt"].get("a_iso", 0)   + toggles["u_opt"].get("b_iso", 0)   + toggles["u_opt"].get("prod_s1", 0)

    total_red = (base_total - opt_total) / base_total * 100.0 if base_total else 0.0
    mult_red  = (base_mult  - opt_mult)  / base_mult  * 100.0 if base_mult  else 0.0

    print("\n================ VCD SWITCHING-POWER REPORT (5,000 CYCLES) ================")
    print("Baseline Unisolated MAC (u_base):")
    for k, v in sorted(toggles["u_base"].items()):
        print(f"  {k:<10}: {v:>8} bit transitions")
    print(f"  TOTAL     : {base_total:>8} bit transitions\n")

    print("Operand-Isolated Pipelined MAC (u_opt):")
    for k, v in sorted(toggles["u_opt"].items()):
        print(f"  {k:<10}: {v:>8} bit transitions")
    print(f"  TOTAL     : {opt_total:>8} bit transitions\n")

    print(f"--> Multiplier Datapath Toggle Reduction : {mult_red:.2f}%")
    print(f"--> Overall Total Toggle Reduction       : {total_red:.2f}% (incl. pipeline reg overhead)")
    print("===========================================================================")

if __name__ == "__main__":
    profile_vcd(VCD_FILE)