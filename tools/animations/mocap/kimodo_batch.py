"""Generates every motion in prompts.json with NVIDIA Kimodo, paying the Llama load once.

Usage (the Kimodo venv's python, from anywhere):
    <kimodo>/.venv/Scripts/python.exe tools/animations/mocap/kimodo_batch.py <kimodo-runner dir> [name ...]

The runner (encode_prompts.py, generate_motion.py) is the local split-memory wrapper
round kimodo_gen; see the roblox-ai-animation skill. Encoding squeezes a 16 GB PC for a
few minutes: close games first. Writes <runner>/outputs/<name>/<name>_NN.npz per sample;
kimodo_export.py turns the picked samples into the repo's JSON.
"""
import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
MODEL = "Kimodo-SOMA-RP-v1.2"  # SOMA checkpoints may ship; never the SMPL-X one (R&D only)


def main():
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    runner, wanted = sys.argv[1], set(sys.argv[2:])
    with open(os.path.join(HERE, "prompts.json"), encoding="utf-8") as f:
        motions = [m for m in json.load(f)["motions"] if not wanted or m["name"] in wanted]
    if not motions:
        raise SystemExit(f"no motion named {sorted(wanted)} in prompts.json")

    subprocess.run([sys.executable, os.path.join(runner, "encode_prompts.py"), *(m["prompt"] for m in motions)],
                   check=True, cwd=runner)
    for m in motions:
        out = os.path.join(runner, "outputs", m["name"], m["name"])
        os.makedirs(os.path.dirname(out), exist_ok=True)
        subprocess.run([sys.executable, os.path.join(runner, "generate_motion.py"), m["prompt"],
                        "--model", MODEL, "--duration", str(m["duration"]), "--num_samples", str(m["samples"]),
                        "--seed", str(m["seed"]), "--output", out], check=True, cwd=runner)
        print(f"{m['name']}: done -> {os.path.dirname(out)}", flush=True)


if __name__ == "__main__":
    main()
