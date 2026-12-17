#ifndef BITCHPLAY_AUDIO_RESET_FLAG_H
#define BITCHPLAY_AUDIO_RESET_FLAG_H
#include <stdatomic.h>
#include <stdbool.h>
#include <stdlib.h>
_Static_assert(ATOMIC_BOOL_LOCK_FREE == 2, "Audio reset flag must be lock-free");

typedef struct BitchPlayAudioResetFlag { atomic_bool pending; } BitchPlayAudioResetFlag;
static inline BitchPlayAudioResetFlag *BitchPlayAudioResetFlagCreate(void) {
  BitchPlayAudioResetFlag *flag = malloc(sizeof(*flag));
  if (flag) atomic_init(&flag->pending, false);
  return flag;
}
static inline void BitchPlayAudioResetFlagRequest(BitchPlayAudioResetFlag *flag) {
  atomic_store_explicit(&flag->pending, true, memory_order_release);
}
static inline bool BitchPlayAudioResetFlagConsume(BitchPlayAudioResetFlag *flag) {
  return atomic_exchange_explicit(&flag->pending, false, memory_order_acquire);
}
static inline void BitchPlayAudioResetFlagDestroy(BitchPlayAudioResetFlag *flag) { free(flag); }
#endif
