#!/usr/bin/env python3
"""把实验分成若干批，输出 JSON 数组，每项是一批用空格分隔的实验 id，供 CI 的 matrix 使用。

GitHub Actions 的一个 matrix 最多 256 个作业，实验数早已超过，所以按批而不是按实验展开。
按实验 id 的 CRC32 分批：新增实验不会挪动已有实验的批次，CI 按批缓存的下载因此一直有效。用法：batch-experiments.py <批数> [tier ...]
"""
import json
import subprocess
import zlib
import sys
from pathlib import Path

count = int(sys.argv[1])
script = Path(__file__).with_name("list-experiments.py")
ids = subprocess.run([sys.executable, str(script), *sys.argv[2:]], check=True, capture_output=True, text=True).stdout.split()
batches = [[] for _ in range(count)]
for i in ids:
    batches[zlib.crc32(i.encode()) % count].append(i)
print(json.dumps([" ".join(b) for b in batches if b]))
