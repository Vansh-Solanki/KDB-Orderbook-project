"""Phase A.7: inspect a collector JSONL log for message counts, size, and sequence gaps."""

import argparse
import json
from pathlib import Path


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("log", type=Path)
    args = parser.parse_args()

    total_messages = 0
    event_type_counts = {}
    seq_nums = []
    first_ts = last_ts = None
    parse_errors = 0

    with args.log.open("r", encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            total_messages += 1
            try:
                d = json.loads(line)
            except json.JSONDecodeError:
                parse_errors += 1
                continue

            seq = d.get("sequence_num")
            if seq is not None:
                seq_nums.append(seq)

            ts = d.get("timestamp")
            if ts:
                if first_ts is None:
                    first_ts = ts
                last_ts = ts

            for ev in d.get("events", []):
                t = ev.get("type", "<no type>")
                event_type_counts[t] = event_type_counts.get(t, 0) + 1

    size_mb = args.log.stat().st_size / (1024 * 1024)

    print(f"File: {args.log}")
    print(f"Size: {size_mb:.1f} MB")
    print(f"Total lines/messages: {total_messages}")
    print(f"JSON parse errors: {parse_errors}")
    print(f"Time range: {first_ts}  ->  {last_ts}")
    print(f"Event type counts: {event_type_counts}")

    if seq_nums:
        gaps = []
        for a, b in zip(seq_nums, seq_nums[1:]):
            if b != a + 1:
                gaps.append((a, b, b - a - 1))
        print(f"Sequence range: {seq_nums[0]} -> {seq_nums[-1]} ({len(seq_nums)} numbered messages)")
        print(f"Number of gaps: {len(gaps)}")
        if gaps:
            missing_total = sum(g[2] for g in gaps)
            print(f"Total missing sequence numbers across gaps: {missing_total}")
            print("First 10 gaps (prev_seq, next_seq, missing_count):")
            for g in gaps[:10]:
                print(f"  {g}")
    else:
        print("No sequence_num field found in messages.")


if __name__ == "__main__":
    main()
