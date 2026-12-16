# Applied after synth_design; the launcher sets TIMING_CLK_NS for each run.
# External input and output delays are intentionally not constrained.
create_clock -name sys_clk -period $::env(TIMING_CLK_NS) [get_ports clk]
