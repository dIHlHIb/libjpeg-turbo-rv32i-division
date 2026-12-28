// Runs one firmware image on PicoRV32 and compares the JPEG it produces.
// usage: Vpicorv32 firmware.bin job.bin expected.jpg [memory wait cycles, 0 or 1]
// Prints the clock cycles between the two marker stores.
#include "Vpicorv32.h"
#include "verilated.h"
#include <cstdint>
#include <cstring>
#include <fstream>
#include <iostream>
#include <iterator>
#include <stdexcept>
#include <vector>
using Bytes = std::vector<uint8_t>;
static Bytes load(const char *path) {
  std::ifstream s(path, std::ios::binary);
  if (!s) throw std::runtime_error(path);
  return Bytes(std::istreambuf_iterator<char>(s), {});
}
int main(int argc, char **argv) {
  if (argc != 4 && argc != 5) return 2;
  const bool slow = argc == 5 && argv[4][0] == '1';
  const uint32_t JOB = 0x80000, OUT = 0xe0000, IO = 0x200000;
  Bytes mem(IO), prog = load(argv[1]), job = load(argv[2]), want = load(argv[3]);
  if (prog.size() >= JOB || job.size() > OUT - JOB || want.size() > 0x1fff8) return 3;
  memcpy(mem.data(), prog.data(), prog.size());
  memcpy(mem.data() + JOB, job.data(), job.size());
  Vpicorv32 cpu;
  cpu.irq = 0; cpu.pcpi_rd = 0; cpu.pcpi_wr = 0; cpu.pcpi_wait = 0; cpu.pcpi_ready = 0;
  bool waited = false;
  uint64_t start = 0;
  for (uint64_t t = 0; t < 1000000000; t++) {
    // All outputs read here are registers of the core, so one evaluation per edge is enough.
    cpu.clk = 0; cpu.eval();
    cpu.resetn = t >= 5; cpu.mem_ready = slow ? waited : 1;
    const uint32_t addr = cpu.mem_addr & ~3u;
    uint32_t word = 0;
    if (addr < IO) memcpy(&word, mem.data() + addr, 4);
    cpu.mem_rdata = word;
    const bool write = cpu.resetn && cpu.mem_valid && cpu.mem_ready && cpu.mem_wstrb;
    if (slow) waited = cpu.resetn && cpu.mem_valid && !cpu.mem_ready;
    const unsigned strobe = cpu.mem_wstrb;
    const uint32_t data = cpu.mem_wdata;
    cpu.clk = 1; cpu.eval();
    if (cpu.trap) { std::cerr << "trap at cycle " << t << "\n"; return 4; }
    if (!write) continue;
    if (addr == IO) { start = t; continue; }
    if (addr == IO + 4) {
      uint32_t n; memcpy(&n, mem.data() + OUT, 4);
      if (!start || data || n != want.size() || memcmp(want.data(), mem.data() + OUT + 4, n)) {
        std::cerr << "output differs: status " << data << ", " << n << " bytes, expected "
                  << want.size() << "\n";
        return 5;
      }
      std::cout << t - start << "\n";
      return 0;
    }
    if (addr >= IO) return 6;
    for (unsigned i = 0; i < 4; i++)
      if (strobe & (1u << i)) mem[addr + i] = data >> (8 * i);
  }
  return 7;
}
