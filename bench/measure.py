#!/usr/bin/env python3
"""Compile libjpeg-turbo 3.2.2 for RV32I with and without the patch, run it on
PicoRV32 and compare every JPEG with a native build of the unmodified source.

  measure.py --source DIR --core picorv32.v GROUP [GROUP ...]

GROUP is one of: images, wait, barrel, modes, tables, edge, options.
Nothing is downloaded. --source is an unpacked, unmodified libjpeg-turbo 3.2.2.
"""
import argparse, json, os, random, re, shlex, shutil, struct, subprocess, sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
PATCH = HERE.parent / 'libjpeg-turbo-3.2.2-rv32i.patch'
VARIANTS = {'stock': 0, 'divide': 1, 'combined': 2}
ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument('groups', nargs='+', choices=['images', 'wait', 'barrel', 'modes', 'tables', 'edge', 'options'])
ap.add_argument('--source', type=Path, required=True)
ap.add_argument('--core', type=Path, required=True, help='picorv32.v')
ap.add_argument('--build', type=Path, default=Path('build'))
ap.add_argument('--cross', default='riscv64-elf-', help='prefix of gcc and objcopy')
ap.add_argument('--cross-flags', default='', help='extra flags for the cross gcc')
ap.add_argument('--compiler', help='other C compiler command, e.g. "clang --target=riscv32-unknown-elf"; '
                'gcc still links')
ap.add_argument('--verilator', default='verilator')
ap.add_argument('--out', type=Path, help='append JSON lines to this file')
args = ap.parse_args()
B = args.build.resolve()
B.mkdir(parents=True, exist_ok=True)
if any(B.iterdir()):
    ap.error('use an empty --build directory to avoid stale sources, objects or simulators')


def run(cmd, **kw):
    p = subprocess.run([str(c) for c in cmd], stdout=subprocess.PIPE, stderr=subprocess.PIPE, **kw)
    if p.returncode:
        sys.exit(f'failed ({p.returncode}): {" ".join(map(str, cmd))[:400]}\n{p.stderr.decode()[-2000:]}')
    return p.stdout


# ---------------------------------------------------------------- sources
def trees():
    stock, patched = B / 'stock', B / 'patched'
    if not patched.exists():
        for t in (stock, patched):
            shutil.copytree(args.source / 'src', t / 'src', dirs_exist_ok=True)
        run(['patch', '-p1', '-s', '-i', PATCH], cwd=patched)
    return stock, patched


def config(where, size_t):
    where.mkdir(exist_ok=True)
    (where / 'jconfig.h').write_text(
        '#define JPEG_LIB_VERSION 80\n#define C_ARITH_CODING_SUPPORTED 1\n'
        '#ifndef BITS_IN_JSAMPLE\n#define BITS_IN_JSAMPLE 8\n#endif\n')
    (where / 'jconfigint.h').write_text(
        '#define BUILD "bench"\n#define HIDDEN\n#define INLINE inline\n#define THREAD_LOCAL\n'
        '#define FALLTHROUGH __attribute__((fallthrough));\n#define PACKAGE_NAME "libjpeg-turbo"\n'
        f'#define VERSION "3.2.2"\n#define SIZEOF_SIZE_T {size_t}\n#define NO_GETENV\n#define NO_PUTENV\n')
    return where


def encoder_files(tree):
    cm = (args.source / 'CMakeLists.txt').read_text().split('set(JPEG_SOURCES ', 1)[1].split(')', 1)[0]
    names = re.findall(r'src/([^\s)]+\.c)', cm) + ['jaricom.c', 'jcarith.c']
    keep = lambda n: n.startswith(('jc', 'jfdct', 'jutils', 'jmem')) or n in ('jpeg_nbits.c', 'jaricom.c')
    return [tree / 'src' / n for n in dict.fromkeys(names) if keep(Path(n).name)]


TOUCHED = ('jcdctmgr-8.c', 'jfdctint-8.c')


def firmware(variant, opt=('-O3', '-funroll-loops')):
    """Link one image. Only the two patched modules differ between variants.
    'stock' is the patched source with the switch off. It must link to the same
    image as the unmodified source, here called 'original'."""
    stock, patched = trees()
    cfg = config(B / 'cfg32', 4)
    d = B / ('fw' + ('-other' if args.compiler else '') + ''.join(opt))
    d.mkdir(exist_ok=True)
    abi = ['-march=rv32i', '-mabi=ilp32']
    gcc = [args.cross + 'gcc', *shlex.split(args.cross_flags), *abi]
    cc = [*shlex.split(args.compiler), *abi] if args.compiler else gcc
    flags = ['-msmall-data-limit=0', '-ffreestanding', '-fno-builtin', '-ffunction-sections',
             '-fdata-sections', *opt, '-I', cfg, '-isystem', HERE / 'include']
    objs = []
    for f in encoder_files(stock) + [HERE / 'encode.c', HERE / 'start.S']:
        if f.name in TOUCHED:
            o = d / f'{f.stem}-{variant}.o'
            tree = stock if variant == 'original' else patched
            src, inc = tree / 'src/wrapper' / f.name, tree / 'src'
            extra = [f'-DJPEG_RV32_SOFT_QUANT={VARIANTS.get(variant, 0)}']
        else:
            o, src, extra, inc = d / (f.stem + '.o'), f, [], stock / 'src'
        if not o.exists() or o.stat().st_mtime < f.stat().st_mtime:
            run([*(gcc if src.suffix == '.S' else cc), *flags, *extra, '-I', inc, '-c', src, '-o', o])
        objs.append(o)
    elf, image = d / f'{variant}.elf', d / f'{variant}.bin'
    run([*gcc, '-nostdlib', '-Wl,--gc-sections,--no-relax', '-T', HERE / 'link.ld', *objs, '-lgcc', '-o', elf])
    run([args.cross + 'objcopy', '-O', 'binary', elf, image])
    if variant == 'stock' and image.read_bytes() != firmware('original', opt).read_bytes():
        sys.exit('the disabled patch changes the program')
    return image


def native():
    """Reference encoder: unmodified scalar sources compiled for this machine."""
    exe = B / 'reference'
    if not exe.exists():
        stock, _ = trees()
        run(['cc', '-O1', '-w', '-DHOST', '-I', config(B / 'cfg64', 8), '-I', stock / 'src',
             *encoder_files(stock), HERE / 'encode.c', '-o', exe])
    return exe


def simulator(barrel):
    d = B / f'core{barrel}'
    exe = d / 'Vpicorv32'
    if not exe.exists():
        run([args.verilator, '--cc', '--exe', '--build', '-j', '1', '--top-module', 'picorv32',
             '--prefix', 'Vpicorv32', f'-GBARREL_SHIFTER={barrel}', '-MAKEFLAGS', 'OPT_FAST=-O3', '-Wno-fatal', '--Mdir', d,
             args.core.resolve(), HERE / 'sim.cpp'])
    return exe


# ---------------------------------------------------------------- jobs
def picture(name):
    raw = (args.source / 'testimages' / name).read_bytes()
    if name.endswith('.ppm'):
        head = re.match(rb'P6\s+(?:#[^\n]*\n\s*)*(\d+)\s+(\d+)\s+255\s', raw)
        w, h = int(head[1]), int(head[2])
        return w, h, raw[head.end():head.end() + 3 * w * h]
    off, = struct.unpack_from('<I', raw, 10)
    w, h, _, bits, packed = struct.unpack_from('<iiHHI', raw, 18)
    assert bits == 24 and packed == 0 and h > 0
    stride = (3 * w + 3) // 4 * 4
    rows = [raw[off + (h - 1 - y) * stride:][:3 * w] for y in range(h)]
    return w, h, b''.join(bytes(v for x in range(w) for v in r[3 * x:3 * x + 3][::-1]) for r in rows)


def crop(pic, w, h):
    W, H, p = pic
    x, y = (W - w) // 2, (H - h) // 2
    return w, h, b''.join(p[3 * ((y + j) * W + x):][:3 * w] for j in range(h))


FIELDS = ('quality h v progressive optimize arithmetic dct restart smoothing tables baseline').split()
DEFAULT = dict(quality=75, h=2, v=2, progressive=0, optimize=0, arithmetic=0, dct=0, restart=0,
               smoothing=0, tables=0, baseline=1)


def job(name, pic, table=None, gray=False, **opt):
    w, h, p = pic
    if gray:
        p = p[1::3]
        opt.setdefault('h', 1), opt.setdefault('v', 1)
    o = {**DEFAULT, **opt}
    assert set(o) == set(FIELDS)
    table = table or [[1] * 64] * 2
    body = struct.pack('<14I', w, h, 1 if gray else 3, *(o[k] for k in FIELDS))
    body += struct.pack('<128I', *table[0], *table[1]) + p
    f, ref = B / f'{name}.job', B / f'{name}.jpg'
    f.write_bytes(struct.pack('<I', len(body)) + body)
    run([native(), f, ref])
    return dict(name=name, width=w, height=h, job=f, jpg=ref)


def report(group, j, variants=VARIANTS, barrel=0, wait=0, opt=('-O3', '-funroll-loops')):
    row = dict(group=group, case=j['name'], width=j['width'], height=j['height'], barrel=barrel,
               wait=wait, compiler='other' if args.compiler else 'gcc', flags=' '.join(opt), jpeg_bytes=j['jpg'].stat().st_size, cycles={})
    for v in variants:
        row['cycles'][v] = int(run([simulator(barrel), firmware(v, opt), j['job'], j['jpg'], wait]))
    c = row['cycles']
    row['stock_over_combined'] = round(c['stock'] / c['combined'], 3)
    row['percent_below_divide'] = round(100 * (1 - c['combined'] / c['divide']), 2)
    line = json.dumps(row)
    print(line, flush=True)
    if args.out:
        with args.out.open('a') as f:
            f.write(line + '\n')


def main():
    small = crop(picture('vgl_6434_0018a.bmp'), 32, 32)
    rng = random.Random(1)
    for g in args.groups:
        if g == 'images':
            report(g, job('bird', picture('shira_bird8.bmp')))
            report(g, job('vgl1', picture('vgl_6434_0018a.bmp')))
            report(g, job('vgl2', picture('vgl_6548_0026a.bmp')))
            report(g, job('testorig', picture('testorig.ppm')))
        elif g == 'wait':
            report(g, job('vgl1', picture('vgl_6434_0018a.bmp')), wait=1)
        elif g == 'barrel':
            report(g, job('vgl1', picture('vgl_6434_0018a.bmp')), barrel=1)
        elif g == 'modes':
            for name, o in {'gray': dict(gray=True), '444': dict(h=1, v=1), '422': dict(v=1), '440': dict(h=1),
                            'optimized': dict(optimize=1), 'progressive': dict(progressive=1),
                            'arithmetic': dict(arithmetic=1), 'arith-progressive': dict(arithmetic=1, progressive=1),
                            'restart': dict(restart=1), 'smoothing': dict(smoothing=50),
                            'ifast': dict(dct=1), 'float': dict(dct=2)}.items():
                report(g, job('mode-' + name, small, **o))
        elif g == 'tables':
            for q in (1, 10, 25, 50, 75, 90, 95, 100):
                report(g, job(f'q{q}', small, quality=q))
            flat = lambda v: [[v] * 64] * 2
            rand = lambda lo, hi: [[rng.randint(lo, hi) for _ in range(64)] for _ in range(2)]
            for name, t, o in [
                    ('q1-16bit', None, dict(quality=1, baseline=0)),
                    ('flat1', flat(1), dict(tables=1)), ('flat2', flat(2), dict(tables=1)),
                    ('flat16', flat(16), dict(tables=1)), ('flat255', flat(255), dict(tables=1)),
                    ('random8', rand(1, 255), dict(tables=1)),
                    ('random-small', rand(1, 12), dict(tables=1)),
                    ('random16', rand(1, 32767), dict(tables=1, baseline=0))]:
                report(g, job('table-' + name, small, table=t, **o))
        elif g == 'edge':
            # 8 * 8193 wraps to 8 in UINT16, and a zero entry is treated as divisor 1.
            wrap = [[8191 + 2 * (i % 2) for i in range(64)]] * 2
            report(g, job('table-wrap', small, table=wrap, tables=1, baseline=0))
            zeros = [[0 if i >= 56 else 7 for i in range(64)]] * 2
            report(g, job('table-zeros', small, table=zeros, tables=2))
        elif g == 'options':
            for opt in (('-O3',), ('-O2',), ('-Os',)):
                report(g, job('small', small), opt=opt)


main()
