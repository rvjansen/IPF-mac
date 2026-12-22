"""Bundle RXBIN data for the interpreter without any host machine code."""
from pathlib import Path
import sys

with Path("packages.c").open("w") as out:
    print('#include "jit/rxvm_jit_auto.h"', file=out)
    for path in map(Path, sys.argv[1:]):
        name = path.stem
        print(f'static const unsigned char data_{name}[] = {{', file=out)
        data = path.read_bytes()
        for i in range(0, len(data), 24):
            print(','.join(map(str, data[i:i+24])) + ',', file=out)
        print('};', file=out)
        print(f'const rxvm_forge_package_v1 rxforge_pkg_{name} = {{'
              f'.rxbin_data=data_{name}, .rxbin_size=sizeof(data_{name})}};', file=out)
