"""Read-only: raycasts the live terrain of the open Wild West place over a square region and
saves surface height + material per sample, for texture preview renders.

    python -X utf8 sample_region.py <centre_x> <centre_z> <size_studs> <samples_per_side> <out.json>

Runs through the barber mcpc stdio client so the sample never passes through a chat.
"""
import json
import sys
import time

sys.path.insert(0, r"C:\Users\brand\Documents\Projects\barber-offline-render\studio")
from mcpc import Client  # noqa: E402

PLACE_ID = 90935943938329
CELLS_PER_CALL = 8192  # keeps each result under the bridge's ~100k character cut-off
HEIGHT_OFFSET = 512  # surface heights run about -100..1000; shifted to encode as 0..4095
ALPHABET = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz+/"


def text_of(result):
    return "".join(p.get("text", "") for p in result.get("content", []) if p.get("type") == "text")


def main():
    cx, cz, size, n, out_path = float(sys.argv[1]), float(sys.argv[2]), float(sys.argv[3]), int(sys.argv[4]), sys.argv[5]
    rows_per_call = max(1, CELLS_PER_CALL // n)
    c = Client()
    c.init()

    def call(tool, args):
        r = c.request("tools/call", {"name": tool, "arguments": args}, timeout=900)
        t = text_of(r)
        if r.get("isError"):
            raise RuntimeError(f"{tool} failed: {t[:500]}")
        return t

    studio_id = None
    for _ in range(5):
        for s in json.loads(call("list_roblox_studios", {})).get("studios", []):
            if s.get("placeId") == PLACE_ID:
                studio_id = s["id"]
        if studio_id:
            break
        time.sleep(1)
    if not studio_id:
        raise RuntimeError("Wild West place not open in Studio")

    def luau(code):
        return call("execute_luau", {"studio_id": studio_id, "datamodel_type": "Edit", "code": code})

    materials = json.loads(luau("""local names = {}
for i, m in Enum.Material:GetEnumItems() do names[i] = m.Name end
return game:GetService("HttpService"):JSONEncode(names)"""))

    rows = []
    for j0 in range(0, n, rows_per_call):
        j1 = min(n, j0 + rows_per_call) - 1
        text = luau(f"""local SIZE, CX, CZ, N = {size}, {cx}, {cz}, {n}
local step = SIZE / N
local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Include
params.FilterDescendantsInstances = {{ workspace.Terrain }}
local A = "{ALPHABET}"
local idx = {{}}
for i, m in Enum.Material:GetEnumItems() do idx[m] = i end
local rows = {{}}
for j = {j0}, {j1} do
  local row = table.create(N * 3)
  for i = 0, N - 1 do
    local x = CX - SIZE / 2 + (i + 0.5) * step
    local z = CZ - SIZE / 2 + (j + 0.5) * step
    local r = workspace:Raycast(Vector3.new(x, 3000, z), Vector3.new(0, -6000, 0), params)
    if r then
      local k = idx[r.Material]
      local h = math.clamp(math.floor(r.Position.Y * 4 + 0.5) + {HEIGHT_OFFSET * 4}, 0, 262143)
      table.insert(row, string.sub(A, k, k))
      table.insert(row, string.sub(A, h // 4096 + 1, h // 4096 + 1))
      table.insert(row, string.sub(A, (h // 64) % 64 + 1, (h // 64) % 64 + 1))
      table.insert(row, string.sub(A, h % 64 + 1, h % 64 + 1))
    else
      table.insert(row, "....")
    end
  end
  table.insert(rows, table.concat(row))
end
return table.concat(rows, ",")""")
        got = text.strip().split(",")
        if len(got) != j1 - j0 + 1 or any(len(r) != n * 4 for r in got):
            raise RuntimeError(f"rows {j0}..{j1}: bad chunk")
        rows.extend(got)
    print(f"sampled {n}x{n} round ({cx}, {cz}), {size} studs", flush=True)

    val = {ch: i for i, ch in enumerate(ALPHABET)}
    heights, mats = [], []
    for row in rows:
        hrow, mrow = [], []
        for i in range(n):
            cell = row[4 * i: 4 * i + 4]
            if cell[0] == ".":
                raise RuntimeError("a sample hit no terrain")
            mrow.append(materials[val[cell[0]]])  # Luau wrote A[k] for 1-based k: alphabet index k-1 = list index
            hrow.append((val[cell[1]] * 4096 + val[cell[2]] * 64 + val[cell[3]]) / 4 - HEIGHT_OFFSET)
        heights.append(hrow)
        mats.append(mrow)
    json.dump({"centre": [cx, cz], "size": size, "n": n, "heights": heights, "materials": mats}, open(out_path, "w"))
    c.close()


if __name__ == "__main__":
    main()
