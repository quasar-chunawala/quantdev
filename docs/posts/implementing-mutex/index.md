---
title: "Implementing a mutex"
author: "`dev::author`"
date: "2026-12-25"
categories: [C++]
subcategory: "Concurrency"
toc: true
toc-depth: 3
---

# Introduction.

A mutex is a synchronization primitive that can be used to prevent data-races and protect shared data. Three important considerations for a mutex are:

- Is the mutex reentrant?
- Thread-safety.
- Write good tests.

## Spinlock based implementation of a mutex.

```cpp
#include <iostream>
#include <atomic>
#include <thread>

struct mutex {
    void lock() {
        while (locked_.test_and_set(std::memory_order_acquire)) {
            std::this_thread::yield();
            // locked_.wait(true);          // C++20
        }
    }

    void unlock() {
        locked_.clear(std::memory_order_release);
    }
private:
    std::atomic_flag locked_ = ATOMIC_FLAG_INIT;

};
```
In the above implementation, if the lock is taken, `test_and_set()` will return the old value of `locked_`, which is `true` and we keep spinning. 

Note that, `std::this_thread::yield()` is a hint to the OS to relinquish control and run any other higher-priority thread waiting in the queue. This may result in a thread context-switch. 

Also, the standard explicitly says that, you cannot call `unlock()` on a mutex that you do not own. If the thread calling `unlock()` on a mutex, is not the same as the owner of the lock on the mutex, this results in undefined behavior. 

## `std::atomic_flag::wait(bool old, std::memory_order order)` API

C++20 introduced atomic waiting operations on `std::atomic_flag`. In pseudo-code, `wait(old_value)` works as follows:

```cpp
while(true){
    if(x.test() == old_value){
        // Block until x is notified using notify_one() or notify_all(), or the thread is unblocked spuriously
    }
    else{
        break;
    }
}
```

## A futex-style spinlock

```cpp
#include <iostream>
#include <atomic>
#include <thread>

struct mutex {
    void lock() {
        while (locked_.test_and_set(std::memory_order_acquire)) {
            locked_.wait(true);      
        }
    }

    void unlock() {
        locked_.clear(std::memory_order_release);
        locked_.notify_one();
    }
private:
    std::atomic_flag locked_ = ATOMIC_FLAG_INIT;
};
```

# Mutex with an exponential backoff strategy

```cpp
#include <array>
#include <thread>
#include <atomic>
#include <emmintrin.h>

class Mutex
{
public:
    
    void lock()
    {
        // Use an exponential backoff strategy
        for(auto i{0uz}; i < 5u; ++i){
            if(try_lock())
                return;
        }

        for(auto i{0uz}; i < 10u; ++i){
            if(try_lock())
                return;

            _mm_pause();
        }

        for(auto i{0uz}; 3000u; ++i){
            if(try_lock())
                return;

            for(auto j{0uz}; j < 10; ++j){
                _mm_pause();
            }

            std::this_thread::yield();
        }
    }

    void unlock()
    {
        locked_.clear();
    }

    bool try_lock(){
        return !locked_.test_and_set();
    }
private:
    std::atomic_flag locked_{ false };
};
```