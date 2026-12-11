#!/usr/bin/env python3
"""把实验分成若干批，输出 JSON 数组，每项是一批用空格分隔的实验 id，供 CI 的 matrix 使用。

GitHub Actions 的一个 matrix 最多 256 个作业，实验数早已超过，所以按批而不是按实验展开。
轮流分配，让同一专题的实验分散到不同的批里。用法：batch-experiments.py <批数> [tier ...]
"""
import json
import subprocess
import sys
from pathlib import Path

count = int(sys.argv[1])
script = Path(__file__).with_name("list-experiments.py")
ids = subprocess.run([sys.executable, str(script), *sys.argv[2:]], check=True, capture_output=True, text=True).stdout.split()
batches = [ids[i::count] for i in range(min(count, len(ids)))]
print(json.dumps([" ".join(b) for b in batches]))
