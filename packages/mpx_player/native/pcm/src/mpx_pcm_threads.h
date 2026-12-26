// Threads, locks and clocks of the systems the path is built for, no more than
// it needs. Times are nanoseconds.

#ifndef MPX_PCM_THREADS_H_
#define MPX_PCM_THREADS_H_

#include <stdint.h>

#if defined(_WIN32)

#define WIN32_LEAN_AND_MEAN
#include <process.h>
#include <windows.h>

typedef SRWLOCK pcm_mutex;
typedef CONDITION_VARIABLE pcm_wake;

static inline void pcm_mutex_init(pcm_mutex* mutex) { InitializeSRWLock(mutex); }
static inline void pcm_mutex_destroy(pcm_mutex* mutex) { (void)mutex; }
static inline void pcm_mutex_lock(pcm_mutex* mutex) {
  AcquireSRWLockExclusive(mutex);
}
static inline void pcm_mutex_unlock(pcm_mutex* mutex) {
  ReleaseSRWLockExclusive(mutex);
}

static inline void pcm_wake_init(pcm_wake* wake) {
  InitializeConditionVariable(wake);
}
static inline void pcm_wake_destroy(pcm_wake* wake) { (void)wake; }
static inline void pcm_wake_signal(pcm_wake* wake) { WakeConditionVariable(wake); }
static inline void pcm_wake_wait(pcm_wake* wake, pcm_mutex* mutex) {
  SleepConditionVariableSRW(wake, mutex, INFINITE, 0);
}
static inline void pcm_wake_wait_for(pcm_wake* wake, pcm_mutex* mutex,
                                     int64_t time) {
  SleepConditionVariableSRW(wake, mutex, (DWORD)(time / 1000000), 0);
}

static inline void pcm_yield(void) { SwitchToThread(); }
static inline void pcm_sleep(int64_t time) {
  Sleep((DWORD)((time + 999999) / 1000000));
}

static inline int64_t pcm_now(void) {
  LARGE_INTEGER ticks;
  LARGE_INTEGER second;
  QueryPerformanceCounter(&ticks);
  QueryPerformanceFrequency(&second);
  // In two parts: the ticks of some days times 1e9 are too many.
  return ticks.QuadPart / second.QuadPart * 1000000000 +
         ticks.QuadPart % second.QuadPart * 1000000000 / second.QuadPart;
}

// The processor's time of the calling thread.
static inline int64_t pcm_thread_time(void) {
  FILETIME created, exited, kernel, user;
  if (!GetThreadTimes(GetCurrentThread(), &created, &exited, &kernel, &user)) {
    return 0;
  }
  const uint64_t in_kernel =
      ((uint64_t)kernel.dwHighDateTime << 32) | kernel.dwLowDateTime;
  const uint64_t in_user =
      ((uint64_t)user.dwHighDateTime << 32) | user.dwLowDateTime;
  return (int64_t)(in_kernel + in_user) * 100;
}

#define PCM_THREAD_RESULT unsigned __stdcall
#define PCM_THREAD_DONE 0
typedef unsigned(__stdcall* pcm_thread_run)(void*);

// Runs `run` on a thread nobody waits for. 0 when there is none.
static inline int pcm_thread_start(pcm_thread_run run, void* data) {
  const HANDLE thread = (HANDLE)_beginthreadex(NULL, 0, run, data, 0, NULL);
  if (thread == NULL) return 0;
  CloseHandle(thread);
  return 1;
}

// Has the calling thread run before whatever draws.
static inline void pcm_thread_hurry(void) {
  SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_HIGHEST);
}

#else

#include <pthread.h>
#include <sched.h>
#include <stddef.h>
#include <time.h>

typedef pthread_mutex_t pcm_mutex;
typedef pthread_cond_t pcm_wake;

static inline void pcm_mutex_init(pcm_mutex* mutex) {
  pthread_mutex_init(mutex, NULL);
}
static inline void pcm_mutex_destroy(pcm_mutex* mutex) {
  pthread_mutex_destroy(mutex);
}
static inline void pcm_mutex_lock(pcm_mutex* mutex) { pthread_mutex_lock(mutex); }
static inline void pcm_mutex_unlock(pcm_mutex* mutex) {
  pthread_mutex_unlock(mutex);
}

static inline struct timespec pcm_timespec(int64_t time) {
  const struct timespec spec = {(time_t)(time / 1000000000),
                                (long)(time % 1000000000)};
  return spec;
}

static inline void pcm_wake_init(pcm_wake* wake) {
#if defined(__APPLE__)
  pthread_cond_init(wake, NULL);
#else
  pthread_condattr_t steady;
  pthread_condattr_init(&steady);
  pthread_condattr_setclock(&steady, CLOCK_MONOTONIC);
  pthread_cond_init(wake, &steady);
  pthread_condattr_destroy(&steady);
#endif
}
static inline void pcm_wake_destroy(pcm_wake* wake) { pthread_cond_destroy(wake); }
static inline void pcm_wake_signal(pcm_wake* wake) { pthread_cond_signal(wake); }
static inline void pcm_wake_wait(pcm_wake* wake, pcm_mutex* mutex) {
  pthread_cond_wait(wake, mutex);
}

static inline void pcm_yield(void) { sched_yield(); }
static inline void pcm_sleep(int64_t time) {
  const struct timespec spec = pcm_timespec(time);
  nanosleep(&spec, NULL);
}

static inline int64_t pcm_clock(clockid_t clock) {
  struct timespec spec;
  clock_gettime(clock, &spec);
  return (int64_t)spec.tv_sec * 1000000000 + spec.tv_nsec;
}

static inline int64_t pcm_now(void) {
#if defined(__APPLE__)
  // The one an audio unit's times are of.
  return pcm_clock(CLOCK_UPTIME_RAW);
#else
  return pcm_clock(CLOCK_MONOTONIC);
#endif
}

static inline void pcm_wake_wait_for(pcm_wake* wake, pcm_mutex* mutex,
                                     int64_t time) {
#if defined(__APPLE__)
  const struct timespec spec = pcm_timespec(time);
  pthread_cond_timedwait_relative_np(wake, mutex, &spec);
#else
  const struct timespec spec = pcm_timespec(pcm_now() + time);
  pthread_cond_timedwait(wake, mutex, &spec);
#endif
}

// The processor's time of the calling thread.
static inline int64_t pcm_thread_time(void) {
  return pcm_clock(CLOCK_THREAD_CPUTIME_ID);
}

#define PCM_THREAD_RESULT void*
#define PCM_THREAD_DONE NULL
typedef void* (*pcm_thread_run)(void*);

// Runs `run` on a thread nobody waits for. 0 when there is none.
static inline int pcm_thread_start(pcm_thread_run run, void* data) {
  pthread_t thread;
  if (pthread_create(&thread, NULL, run, data) != 0) return 0;
  pthread_detach(thread);
  return 1;
}

// Has the calling thread run before whatever draws, where an app may say so.
static inline void pcm_thread_hurry(void) {
#if defined(__APPLE__)
  pthread_setname_np("dev.mpx.pcm");
  pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0);
#endif
}

#endif

#endif  // MPX_PCM_THREADS_H_
