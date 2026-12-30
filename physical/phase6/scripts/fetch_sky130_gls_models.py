#!/usr/bin/env python3
"""Fetch ONLY the official SKY130 HD functional behavioral Verilog models and
UDP primitives used by our Yosys-mapped netlists.

Uses HTTP keep-alive connections and a local cache directory so downloads are
fast, reliable, and resumable.

Source (pinned commit):
  google/skywater-pdk-libs-sky130_fd_sc_hd @ ac7fb61f06e6470b94e8afdf7c25268f62fbd7b1
  License: Apache-2.0
"""

from __future__ import annotations

import concurrent.futures
import hashlib
import http.client
import re
import threading
import time
from pathlib import Path
from typing import Dict, Set, Tuple

ROOT = Path(__file__).resolve().parent.parent.parent.parent
NETLIST_DIR = ROOT / "physical" / "phase6" / "netlists"
PDK_DIR = ROOT / "physical" / "phase6" / "pdk"
CACHE_DIR = PDK_DIR / "gls_cache"
OUT_V = PDK_DIR / "sky130_fd_sc_hd_gls.v"
PIN = "ac7fb61f06e6470b94e8afdf7c25268f62fbd7b1"
HOST = "raw.githubusercontent.com"
PREFIX = f"/google/skywater-pdk-libs-sky130_fd_sc_hd/{PIN}"

_tls = threading.local()


def _get_conn() -> http.client.HTTPSConnection:
    conn = getattr(_tls, "conn", None)
    if conn is None:
        conn = http.client.HTTPSConnection(HOST, timeout=15)
        _tls.conn = conn
    return conn


def _reset_conn() -> None:
    conn = getattr(_tls, "conn", None)
    if conn is not None:
        try:
            conn.close()
        except Exception:
            pass
    _tls.conn = None


def fetch_cached(rel_path: str, cache_name: str, retries: int = 4) -> str:
    cpath = CACHE_DIR / cache_name
    if cpath.exists() and cpath.stat().st_size > 0:
        return cpath.read_text(encoding="utf-8")
    url_path = f"{PREFIX}/{rel_path}"
    last_err: Exception | None = None
    for attempt in range(1, retries + 1):
        try:
            conn = _get_conn()
            conn.request("GET", url_path, headers={"User-Agent": "phase6-gls", "Connection": "keep-alive"})
            resp = conn.getresponse()
            data = resp.read()
            if resp.status == 200:
                txt = data.decode("utf-8")
                cpath.write_text(txt, encoding="utf-8")
                return txt
            elif resp.status == 404:
                raise FileNotFoundError(f"404 for {url_path}")
            else:
                last_err = RuntimeError(f"HTTP {resp.status} for {url_path}")
        except FileNotFoundError:
            raise
        except Exception as e:
            last_err = e
            _reset_conn()
            time.sleep(0.5 * attempt)
    raise RuntimeError(f"Failed to fetch {url_path} after {retries} retries: {last_err}")


def fetch_base(base: str) -> Tuple[str, str]:
    short = base.replace("sky130_fd_sc_hd__", "")
    # Handle lpflow_* and regular cells
    for rel in (
        f"cells/{short}/{base}.functional.v",
        f"cells/{short}/{base}.behavioral.v",
    ):
        try:
            return base, fetch_cached(rel, f"{base}.v")
        except FileNotFoundError:
            continue
    raise RuntimeError(f"Missing functional model for {base}")


def fetch_udp(u: str) -> Tuple[str, str]:
    short = u.replace("sky130_fd_sc_hd__", "")
    # SkyWater HD stores UDP files as models/<dir>/sky130_fd_sc_hd__<dir>.v (or $<VAR>.v)
    dir_lower = short.lower().replace("$", "_")
    candidates = [
        (dir_lower, f"sky130_fd_sc_hd__{dir_lower}.v"),
        (dir_lower, f"{u}.v"),
        (short, f"{u}.v"),
        (dir_lower, f"sky130_fd_sc_hd__{dir_lower}.blackbox.v"),
    ]
    for cand_dir, cand_file in candidates:
        try:
            return u, fetch_cached(f"models/{cand_dir}/{cand_file}", f"udp_{dir_lower}.v")
        except FileNotFoundError:
            continue
    raise RuntimeError(f"Failed to fetch UDP {u} (tried {candidates})")


def strip_includes(t: str) -> str:
    return re.sub(r"(?m)^\s*`include\s+.*$", "", t)


def main() -> int:
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    full_cells: Set[str] = set()
    for p in sorted(NETLIST_DIR.glob("*.sky130.mapped.v")):
        txt = p.read_text(encoding="utf-8")
        for m in re.finditer(r"\bsky130_fd_sc_hd__[a-z0-9_]+_\d+\b", txt):
            full_cells.add(m.group(0))
    bases = sorted({re.sub(r"_\d+$", "", c) for c in full_cells})
    print(f"Found {len(full_cells)} unique sized cells ({len(bases)} unique base families).", flush=True)

    func_texts: Dict[str, str] = {}
    t0 = time.monotonic()
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as ex:
        futs = {ex.submit(fetch_base, b): b for b in bases}
        done = 0
        for f in concurrent.futures.as_completed(futs):
            base, txt = f.result()
            func_texts[base] = txt
            done += 1
            if done % 15 == 0 or done == len(bases):
                print(f"  base models: {done}/{len(bases)} ({time.monotonic()-t0:.1f}s)", flush=True)

    udps_needed: Set[str] = set()
    for txt in func_texts.values():
        stripped = strip_includes(re.sub(r"/\*.*?\*/", "", txt, flags=re.S))
        stripped = re.sub(r"//.*", "", stripped)
        for m in re.finditer(r"\b(sky130_fd_sc_hd__udp_[a-zA-Z0-9_$]+)\b", stripped):
            udps_needed.add(m.group(1))
    print(f"Discovering & fetching UDPs starting from: {sorted(udps_needed)}", flush=True)

    udp_texts: Dict[str, str] = {}
    seen: Set[str] = set()
    todo = set(udps_needed)
    while todo - seen:
        batch = sorted(todo - seen)
        seen.update(batch)
        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as ex:
            for u, txt in ex.map(fetch_udp, batch):
                udp_texts[u] = txt
                stripped = strip_includes(re.sub(r"/\*.*?\*/", "", txt, flags=re.S))
                stripped = re.sub(r"//.*", "", stripped)
                for m in re.finditer(r"\b(sky130_fd_sc_hd__udp_[a-zA-Z0-9_$]+)\b", stripped):
                    if m.group(1) not in seen and m.group(1) != u:
                        todo.add(m.group(1))
    print(f"Fetched {len(udp_texts)} UDPs: {sorted(udp_texts)}", flush=True)

    chunks = [
        "`timescale 1ns/1ps",
        "`celldefine",
        "// Auto-generated from official google/skywater-pdk-libs-sky130_fd_sc_hd",
        f"// Pinned commit: {PIN}",
        "// Apache-2.0 License",
        "",
    ]
    for u in sorted(udp_texts):
        chunks.append(f"// === UDP: {u} ===")
        chunks.append(strip_includes(udp_texts[u]))
    for base in sorted(func_texts):
        chunks.append(f"// === BASE: {base} ===")
        chunks.append(strip_includes(func_texts[base]))

    chunks.append("// === SIZED CELL WRAPPERS ===")
    for cell in sorted(full_cells):
        base = re.sub(r"_\d+$", "", cell)
        clean = re.sub(r"/\*.*?\*/", "", func_texts[base], flags=re.S)
        clean = re.sub(r"//.*", "", clean)
        m = re.search(rf"module\s+{re.escape(base)}\s*\(([^;]+)\);", clean)
        if not m:
            raise RuntimeError(f"Could not parse module header for {base}")
        plist = [tok.strip() for tok in m.group(1).replace("\n", " ").split(",") if tok.strip()]
        pdecl = ", ".join(plist)
        pconn = ", ".join(f".{p}({p})" for p in plist)
        chunks.append(f"module {cell} ({pdecl});")
        for p in plist:
            if re.search(rf"\boutput\b[^;]*\b{re.escape(p)}\b", clean):
                chunks.append(f"    output {p};")
            elif re.search(rf"\binput\b[^;]*\b{re.escape(p)}\b", clean):
                chunks.append(f"    input {p};")
        chunks.append(f"    {base} u_base ({pconn});")
        chunks.append("endmodule")
        chunks.append("")
    chunks.append("`endcelldefine")

    OUT_V.write_text("\n".join(chunks) + "\n", encoding="utf-8")
    h = hashlib.sha256(OUT_V.read_bytes()).hexdigest()
    print(f"[OK] Wrote {OUT_V.relative_to(ROOT)} ({OUT_V.stat().st_size:,} B, {len(udp_texts)} UDPs, {len(func_texts)} bases, {len(full_cells)} sized cells, sha256={h})", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
