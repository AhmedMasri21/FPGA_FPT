from pathlib import Path
import random

N = 16
NUM_RANDOM = 10000

out_path = Path(r"C:\Users\40491140\Documents\posit_multiplier\fpt2026_complexpositmultiplier\ahmed\vhdl_withdsp\complex_vectors.txt")

directed = [
    (0x4000, 0x0000, 0x4000, 0x0000),
    (0x4000, 0x0000, 0x0000, 0x4000),
    (0x0000, 0x4000, 0x0000, 0x4000),
    (0x4000, 0x4000, 0x4000, 0x4000),
    (0x5000, 0x0000, 0x5000, 0x0000),
    (0xC000, 0x0000, 0x4000, 0x0000),
    (0x0000, 0x0000, 0x4000, 0x4000),
    (0x8000, 0x0000, 0x4000, 0x0000),
]

with out_path.open("w") as f:
    for row in directed:
        f.write(" ".join(f"{x:0{N//4}X}" for x in row) + "\n")

    for _ in range(NUM_RANDOM):
        row = tuple(random.getrandbits(N) for _ in range(4))
        f.write(" ".join(f"{x:0{N//4}X}" for x in row) + "\n")

print(f"Wrote {len(directed) + NUM_RANDOM} vectors to {out_path}")