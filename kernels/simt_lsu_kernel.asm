# Word-aligned LW/SW scratchpad verification kernel
# Exercises per-lane effective address calculation, load/store round-trips,
# and masked store protection under a divergent branch.

start:
    laneid x1              # x1 = lane_id (0..7)
    slli   x2, x1, 2       # x2 = byte offset = lane_id * 4 (0..28)
    addi   x3, x1, 100     # x3 = 100 + lane_id
    sw     x3, 0(x2)       # scratchpad[lane_id] = 100 + lane_id
    lw     x4, 0(x2)       # x4 = scratchpad[lane_id]
    addi   x5, x2, 64      # x5 = second array byte offset (64..92)
    add    x6, x4, x1      # x6 = 100 + 2*lane_id
    sw     x6, 0(x5)       # scratchpad[16 + lane_id] = 100 + 2*lane_id
    lw     x7, 0(x5)       # x7 = 100 + 2*lane_id
    addi   x8, x0, 0
    addi   x9, x0, 777
    bne    x1, x8, store_nz
    nop
    join
store_nz:
    sw     x9, 0(x2)       # lanes 1..7 overwrite; lane 0 remains 100
    lw     x10, 0(x2)      # lanes 1..7 read back 777
    join
    ebreak
