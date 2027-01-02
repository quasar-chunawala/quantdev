---
title: "`unique_lock` and `shared_lock`"
author: "`dev::author`"
date: "2026-12-23"
categories: [C++]
subcategory: "Concurrency"
image: "cpp.jpg"
toc: true
toc-depth: 3
filters:
   - include-code-files
---

# `std::scoped_lock` rationale

The `std::scoped_lock` is a RAII wrapper meant to address the most common use case, which is also the simplest use case: we are interested to lock the referenced mutex at the beginning of a scope and unlock it automatically either i) at the end of the scope or ii) if an exception is thrown. That mutex could be a `std::mutex`, or a `std::recursive_timed_mutex`, or a `MySpecialMutex`. `std::scoped_lock` does not care. All it requires is that the mutex provide `lock()` and `unlock()`. The `std::scoped_lock` constructor `lock()`'s the mutex, and the `scoped_lock` destructor `unlock()`'s the mutex. It is as simple as that, and nothing more. 

```{.cpp include="./mutex" start-line=447 end-line=469 code-line-numbers="true" filename="mutex"}
```

An invariant of `scoped_lock` is that it always owns the lock on the referenced mutex. 

The `std::scoped_lock` has a constructor `scoped_lock(MutexTypes&... mutexes)` that takes a pack of references to mutexes. The primary use-case for this is deadlock avoidance. I discuss this at length further ahead. We store the pack of the referenced mutexes in a `std::tuple` as state and invoke the generic `std::lock` algorithm to acquire a lock on the pack of mutexes at once.

```{.cpp include="./mutex" start-line=471 end-line=480 code-line-numbers="true" filename="mutex"}
```

# `unique_lock` rationale

The `std::unique_lock` is a movable RAII wrapper for locking and unlocking mutexes. It may or may not reference a mutex. The `unique_lock` internally holds a raw pointer to the underlying mutex.  The `std::unique_lock` construct models exclusive ownership of a lock on the underlying mutex. The lock may not be owned. Hence, it also stores a boolean flag which is set, when it exclusively owns the lock on the mutex.

```{.cpp include="./unique_lock.h" start-line=31 end-line=39 code-line-numbers="true" filename="mutex/unique_lock.h"}
```

The `unique_lock` is designed such that if an exception is thrown or if the enclosing scope is exited and if the `unique_lock` owns the underlying mutex, it automatically calls `unlock` on the mutex.

```{.cpp include="./unique_lock.h" start-line=58 end-line=61 code-line-numbers="true" filename="mutex/unique_lock.h"}
```

## `std::defer_lock_t`, `std::adopt_lock_t` and `std::try_lock_t` type tags

The single-parameter `std::unique_lock<MutexType>(mutex)` constructor explicitly invokes `.lock()` on the underlying mutex, blocks until such time. 

```{.cpp include="./unique_lock.h" start-line=42 end-line=42 code-line-numbers="true" filename="mutex/unique_lock.h"}
```

We can pass an additional constructor parameter which can be one of the three tag types: `std::defer_lock_t`, `std::adopt_lock_t` and `std::try_lock_t`. 

The client code uses `std::defer_lock_t` type tag, for when additional control and flexibility is required and invoking `.lock()` would be done manually by the client further ahead in the code flow.

```{.cpp include="./unique_lock.h" start-line=44 end-line=44 code-line-numbers="true" filename="mutex/unique_lock.h"}
```

The client code uses `std::try_lock_t` type tag, to try and attempt (once) to acquire an exclusive lock on the mutex, but not block. If locking was successful, the `unique_lock` becomes exclusive owner of the lock.

```{.cpp include="./unique_lock.h" start-line=46 end-line=46 code-line-numbers="true" filename="mutex/unique_lock.h"}
```

The client code uses `std::adopt_lock_t` type tag to declare that the calling thread has already acquired ownership of the lock, and the ownership is being transferred to `unique_lock`.

```{.cpp include="./unique_lock.h" start-line=48 end-line=48 code-line-numbers="true" filename="mutex/unique_lock.h"}
```

## `.lock()` and `.try_lock()`

The `.lock()` and `.try_lock()` methods 

## `.release` 



# `std::lock` and `std::try_lock` algorithms.

Occasionally, a programmer finds it necessary to lock two (or more) mutexes at once. If such an operation is not done properly, there exists a risk of deadlock. By using `std::lock(m1, m2, ...)`, the programmer can safely lock multiple mutexes without the fear of deadlock. The only requirements on these mutex types is that they support `lock`, `unlock` and `try_lock`. The locks need not all be of the same type. 

Let's deep-dive into the $2$-lock version of `std::lock`. It blocks on `l0`, then tries `l1`. If `l1` is busy, `l1.try_lock()` returns `false`, `u0` goes out of scope and upon destruction, as it is a `unique_lock`, unlocks the underlying mutex `l0` and hints to the OS, that the scheduler is free to schedule other threads. 

```{.cpp include="./mutex" start-line=357 end-line=378 code-line-numbers="true" filename="mutex"}
```

You might wonder why we `try_lock()` on `l1` (as opposed to `lock`). This design is meant for deadlock avoidance. Consider the below code snippet to transfer money from one account to another:

```cpp
struct Account{
    std::mutex m_;
    double balance_{1000.0};
};

void transfer_money(Account& from, Account& to, double value){
    std::lock(from.m_, to.m_);
    std::unique_lock u0(from.m_, std::adopt_lock_t);
    std::unique_lock u1(to.m_, std::adopt_lock_t);
    from.balance_ -= value;
    to.balance_ += value;
}
```

Consider two threads `t1` and `t2` that invoke `transferMoney(a, b, 100)` and `transferMoney(b, a, 100)`. 

If `l1.try_lock()` were replaced by `l1.lock()`, it would result in a deadlock. In the failure path, `l0` is unlocked, as `u0` goes out of scope and yielding gives the holder of `l1` (thread `t2` in our example), a chance to finish and release its lock, so our next attempt is much more likely to succeed.

As a consequence of this design, the standard guarantees that whatever order the arguments to `std::lock` are written in, it avoids a deadlock.

However, if there are no other threads of the same or higher priority in the queue, `yield` may have no effect. 

In the success path, `l1.try_lock` returns `true` and both mutexes are locked. If `l1.try_lock()` is successful, we release `l0`, since unlocking the mutexes is the caller's job.

In our next attempt, we first block on `l1`(the lock that just failed), and then try `l0`. 

We keep spinning until both mutexes are locked. 
