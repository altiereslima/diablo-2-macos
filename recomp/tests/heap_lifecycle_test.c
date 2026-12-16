#include "w32.h"
#include <assert.h>
#include <pthread.h>
#include <stdatomic.h>
#include <sys/mman.h>
uint8_t *G_MEM; int w32_protect_memory;

typedef struct { uint32_t heap; uint32_t id; } WorkerArg;
static _Atomic int double_free_wins;
static _Atomic uint32_t race_ptr;
static _Atomic int race_go;

static void *heap_worker(void *arg) {
 WorkerArg *wa = arg;
 uint32_t rng = 0x9e3779b9u ^ (wa->id * 0x85ebca6bu);
 enum { SLOTS = 64 };
 uint32_t ptrs[SLOTS] = {0}, szs[SLOTS] = {0};
 uint8_t tags[SLOTS] = {0};
 for (int step = 0; step < 6000; step++) {
  rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5;
  int s = (int)(rng % SLOTS);
  uint32_t act = (rng >> 8) & 3u;
  if (!ptrs[s]) {
   uint32_t sz = (act == 0) ? 12u : (8u + ((rng >> 10) % 512u));
   uint32_t p = heap_alloc(wa->heap, 0, sz);
   assert(p && !(p & 15u));
   uint8_t tag = (uint8_t)((wa->id * 31u + (uint32_t)step) | 1u);
   memset(G_MEM + p, tag, sz);
   ptrs[s] = p; szs[s] = sz; tags[s] = tag;
  } else {
   assert(heap_size(wa->heap, ptrs[s]) == szs[s]);
   for (uint32_t i = 0; i < szs[s]; i++) assert(G_MEM[ptrs[s] + i] == tags[s]);
   if (act == 1) {
    uint32_t nsz = 8u + ((rng >> 10) % 1024u);
    uint32_t np = heap_realloc(wa->heap, 0, ptrs[s], nsz);
    assert(np && !(np & 15u));
    uint32_t keep = nsz < szs[s] ? nsz : szs[s];
    for (uint32_t i = 0; i < keep; i++) assert(G_MEM[np + i] == tags[s]);
    memset(G_MEM + np, tags[s], nsz);
    ptrs[s] = np; szs[s] = nsz;
   } else {
    assert(heap_free(wa->heap, ptrs[s]));
    ptrs[s] = 0; szs[s] = 0;
   }
  }
 }
 for (int s = 0; s < SLOTS; s++) if (ptrs[s]) {
  for (uint32_t i = 0; i < szs[s]; i++) assert(G_MEM[ptrs[s] + i] == tags[s]);
  assert(heap_free(wa->heap, ptrs[s]));
 }
 return 0;
}

static void *double_free_worker(void *arg) {
 uint32_t h = *(uint32_t *)arg;
 while (!atomic_load_explicit(&race_go, memory_order_acquire)) {}
 uint32_t p = atomic_load_explicit(&race_ptr, memory_order_acquire);
 if (heap_free(h, p)) atomic_fetch_add_explicit(&double_free_wins, 1, memory_order_relaxed);
 return 0;
}

int main(void) {
 G_MEM=mmap(0,1ull<<32,PROT_READ|PROT_WRITE,MAP_PRIVATE|MAP_ANON|MAP_NORESERVE,-1,0); assert(G_MEM!=MAP_FAILED);
 for(unsigned n=(1u<<20)-80;n<=(1u<<20)+80;n++) {
  uint32_t h=heap_create(0,0),p=heap_alloc(h,0,n),q=heap_alloc(h,0,2u<<20);
  assert(p&&q&&vm_committed(p,n)&&vm_committed(q,2u<<20));
  memset(G_MEM+p,0x5a,n); memset(G_MEM+q,0x3c,2u<<20);
  assert(G_MEM[p+n-1]==0x5a); assert(heap_free(h,p)&&heap_free(h,q)&&heap_destroy(h));
 }
 uint32_t h=heap_create(0,0),p=heap_alloc(h,0,64);assert(p);memset(G_MEM+p,0xa5,64);
 const uint32_t bad[]={0xffffffffu,0xfffffff0u,0x80000000u};
 for(unsigned i=0;i<sizeof bad/sizeof *bad;i++) {
  assert(!heap_realloc(h,0,p,bad[i]));assert(!heap_realloc(h,8,p,bad[i]));
  assert(heap_size(h,p)==64&&G_MEM[p+63]==0xa5);
 }
 assert(heap_free(h,p)&&heap_destroy(h));
 for(unsigned i=0;i<1024;i++){h=heap_create(0,0);assert(h&&heap_destroy(h));}
 uint32_t heaps[256];for(int i=0;i<256;i++){heaps[i]=heap_create(0,0);assert(heaps[i]);}
 assert(!heap_create(0,0));assert(heap_destroy(heaps[123]));heaps[123]=heap_create(0,0);assert(heaps[123]);
 for(int i=0;i<256;i++)assert(heap_destroy(heaps[i]));

 /* Multithreaded stress: concurrent alloc/realloc/size/free on a shared heap */
 h = heap_create(0, 0); assert(h);
 enum { NTHREADS = 8 };
 pthread_t th[NTHREADS]; WorkerArg wa[NTHREADS];
 for (int i = 0; i < NTHREADS; i++) { wa[i] = (WorkerArg){h, (uint32_t)(i + 1)}; assert(!pthread_create(&th[i], 0, heap_worker, &wa[i])); }
 for (int i = 0; i < NTHREADS; i++) assert(!pthread_join(th[i], 0));

 /* Concurrent double-free race: exactly one thread may free a given block */
 for (int r = 0; r < 200; r++) {
  uint32_t blk = heap_alloc(h, 0, 12); assert(blk);
  atomic_store_explicit(&double_free_wins, 0, memory_order_relaxed);
  atomic_store_explicit(&race_ptr, blk, memory_order_release);
  atomic_store_explicit(&race_go, 0, memory_order_release);
  pthread_t df[4];
  for (int i = 0; i < 4; i++) assert(!pthread_create(&df[i], 0, double_free_worker, &h));
  atomic_store_explicit(&race_go, 1, memory_order_release);
  for (int i = 0; i < 4; i++) assert(!pthread_join(df[i], 0));
  assert(atomic_load_explicit(&double_free_wins, memory_order_relaxed) == 1);
 }
 assert(heap_destroy(h));

 puts("heap: segment boundaries, overflowing realloc, table exhaustion, slot reuse and multithreaded stress passed");
}
