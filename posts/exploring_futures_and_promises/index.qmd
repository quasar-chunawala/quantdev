---
title: "Futures and promises"
author: "`dev::author`"
date: "2026-12-25"
categories: [C++]
subcategory: "Concurrency"
image: "cpp.jpg"
toc: true
toc-depth: 3
jupyter: quantdev_pipx_kernel
---

# Introduction

A **future** represents an asynchronous computation. A future is a value that might not have yet finished computing yet. This kind of asynchronous value makes it possible for the main thread to continue doing useful work while it waits for the value to become available.

## `std::async` and `std::future`

You can think of futures and promises that are acting as holders and containers for data-transfer between threads in a thread-safe way.

`std::async` API is used to run a callable `f` asynchronously. `std::async` returns a `std::future` that will eventually hold the result of that function call. 

```{python}
%load_ext itikz
```

```{python}
# | code-fold: true
# | code-summary: "Show the code"
#| fig-cap: "Asynchronous execution with std::async and std::future"
%%itikz --temp-dir --tex-packages=tikz,color --tikz-libraries=arrows.meta --implicit-standalone
\begin{tikzpicture}[scale=2.0,transform shape]
  \pagecolor{white}
  \node[draw, minimum height=17pt] (node1) at (-0.58,0.9) {\texttt{fut=std::async(log\_work)}};
  \node[draw, minimum height=16pt, minimum width=204.7640318pt] (node2) at (5.4,-0.5) {\texttt{log\_work}};
  \node[draw, minimum height=17.0000006pt, minimum width=56.9055117pt] (node3) at (9.95,0.9) {\texttt{fut.get()}};
  \node[draw, minimum height=17.0000006pt, minimum width=204.7640313pt] at (5.35,0.9) {main keeps working...};
  \draw[arrows=-Latex] (node1.south) -- (node2.west);

  \draw[arrows=-Latex] (node2.east) -- (node3.south);
\end{tikzpicture}
```

You can pass a launch policy flag as the first parameter to `std::async`. 

- If `std::launch::async` flag is set, then `std::async` calls the callable `f` asynchronously, as if in a new thread of execution.
- If the `std::launch::deferred` flag is set, then `std::async` performs lazy evaluation of `f` in the main thread. `f` is called, when the main thread invokes `.get()` or `.wait()`.
- The default value depends on the library implementation. 

The second parameter is the actual function `f` that we want to call and execute and the last one is the arguments that we pass to it. 

### `.get()` on a future.

A consumer can call `.get()` on a future and access the shared state. The `get()` member function waits until the result of asynchronous computation is ready, and then retrieves the result. It `std::move`s the result out of the shared state and releases the shared state. As a consequence, `.get()` can be called only once. Right after calling this function `valid()` is `false`. If an exception is stored in the shared state referenced by the future, then that exception is propagated to the caller. 

### Minimal example on `std::future` API

```cpp
#include <iostream>
#include <future>
#include <thread>

using namespace std::chrono_literals;
using Clock = std::chrono::steady_clock;

long long ms_since(Clock::time_point t) {
    return std::chrono::duration_cast<std::chrono::milliseconds>(Clock::now() - t).count();
}

double square(double x) {
    std::this_thread::sleep_for(std::chrono::milliseconds(300));
    return x * x;
}

int main() {
    // Start work, keep going and collect the result later.
    std::future<double> f = std::async(std::launch::async, square, 7.0);
    std::cout << "main keeps working while the square is being computed...\n";
    std::cout << "result: " << f.get() << "\n"; // blocks until ready. .get() can be called ONCE.

    // Launch policies.
    auto which_thread = []{ return std::this_thread::get_id(); };
    auto a = std::async(std::launch::async, which_thread);
    auto d = std::async(std::launch::deferred, which_thread);
    // Default policy is async | deferred based on the implementation.

    std::cout   << "main thread: "  << std::this_thread::get_id() << "\n"
                << "launch_async: " << a.get() << "\n"
                << "launch deferred: " << d.get() << "\n";

    // Exceptions cross threads: anything thrown in the asynchronous task, is rethrown by .get()
    auto boom = std::async(std::launch::async, [](){ throw std::runtime_error("Boom!"); });
    try {
        boom.get();
    }catch (std::exception& e) {
        std::cout << "Caught on main: " << e.what() << "\n";
    }

    // A future from std::async with launch policy flag std::launch::async BLOCKS in its destructor
    // until the asynchronous task is done.
    auto start = Clock::now();
    {
        auto f1 = std::async(std::launch::async, square, 1.0);
        auto f2 = std::async(std::launch::async, square, 2.0);
        auto f3 = std::async(std::launch::async, square, 3.0);
    }
    std::cout << "3 futures waited on square(1.0), square(2.0), square(3.0) for "
    << ms_since(start) << " ms(ran in parallel)." << "\n";
}
```
Note that, in the last example, if we change the launch policy to `std::launch::deferred` and we don't wait on the futures, no evaluation is performed and the futures will be destructed.

## `std::promise`

A **promise** is the provider of that result.

Think of `std::promise` as one end, the tin-foil cup of the cup-and-string telephone. `std::promise` is the the end you talk into. `std::future` is the other end your friend listens to. 

The `std::promise` and `std::future` pair implements a producer-consumer communication channel with the promise as the producer and the future as the consumer. The consumer (`std::future`) can can block until the result of the producer (`std::promise`) is available.

Many modern programming languages provide similar asynchronous approaches, such as Python(with the `asyncio` library), Scala(in the `scala.concurrent` library), Rust(in its standard library `std` or crates such as `promising_future`).

You are going to put something into this promise, either set its value or set an exception. `.set_value(v)` will allow the person at the other end to call `.get()` to get the result of a computation. 

The basic principle behind achieving asynchronous execution using promises and futures is that a function we want to run to generate a result is executed in the background, using a new thread or the current one, and a future object is used by the initial thread to retrieve the result computed by the function. This result value will be stored when the function finishes, so meanwhile, the future acts as a placeholder. The asynchronous function will use a promise object to store the result in the future with no need for explicit synchronization mechanisms between the initial thread and the background one. When the value is needed by the initial thread, it will be retrieved from the future object. If the value is still not ready, the initial thread of execution will be blocked until the future becomes ready. 

Using promises and futures improves responsiveness by offloading computations and provides a structured approach to handling asynchronous operations compared to threads and callbacks. 

### The Basic Mechanics 

A promise holds a shared state. The shared state is a memory area that stores the completion status, synchronization mechanisms, and a pointer to the result. It ensures proper communication and synchronization between a promise and a future by enabling the promise to store either a result or an exception, signal when it's complete and allowing the future to access the result, blocking if the promise is not yet ready. The promise can update its shared state using the following operations:

- **Make ready**. The promise stores the result in the shared state and makes the state of the promise to become ready, unblocking any thread waiting on a future associated with the promise.

- **Release**. The promise releases its reference to the shared state, which will be destroyed if this is the last reference. 

- **Abandon**. The promise stores an exception of type `std::future_error` with error code `std::future_errc::broken_promise` making the shared state ready and then releasing it. 

The value of a promise can be set using the `std::promise` function `set_value()` and an exception by using the `set_exception()` function. The result is stored atomically in the promise's shared state, making its state ready. Let's see an example:

```cpp
// Ref: Asynchronous programming with C++
//Javier Reguara Salgado
auto threadFunc = [](std::promise<int> prom){
    try{
        int result = func();
        prom.set_value(result);
    }catch(std::exception& ex){
        prom.set_exception(ex);
    }
}

std::promise<int> prom;
std::jthread t(thread_func, std::move(prom));
```

`set_value()` can throw a `std::future_error` exception if the promise has no shared state (error code set to `no_state`) or the shared state has already a stored result.

`set_value()` can also be used without specifying a value. In that case, it simply makes the state ready. That can be used as a barrier, as we will see later in this blog post. 

### Futures

Futures are defined in the `<future>` header file as `std::future`. 

As we saw earlier, a future is the consumer side of the communication channel. It provides access to the result stored by the promise. 

A `std::future` object must be created from `std::promise` object by calling `get_future()` or through a `std::packaged_task` object or a call to the `std::async` function. 

```cpp
std::promise<int> prom;
std::future<int> fut = prom.get_future();
```

Like promises, futures can be moved but not copied for the smae reasons. To reference the same shared state from multiple futures, we need to use shared futures. 

The `get()` method can be used to retrieve the result. If the shared state is still not ready, this call will block internally calling `wait()`. When the shared state becomes ready, the result value is returned. If an exceptionwas sttored in the shared state, that exception will be retrhrown:

```cpp
try{
    int result = fut.get()
    std::cout << "Result from thread:" << result;
}catch(const std::exception& ex){
    std::cerr << "Exception : " << ex.what() << "\n";
}
```

After calling the `get()` method, `valid()` will return `false`. If for some reason `get()` is called when `valid()` is `false`, the behavior is undefined, but the C++ standard recommends that a `std::future_error` exception is thrown with the `std::future_errc::no_state` error code. 


When a future is destroyed, it releases it shared state reference. If that were the last reference, the shared state would be destroyed. 

## A quick working example

```cpp
#include <algorithm>
#include <chrono>
#include <future>
#include <thread>
#include <vector>
#include <print>

using namespace std::chrono_literals;

int main(){
    std::promise<std::vector<int>> user_list_promise;
    std::promise<std::vector<int>> orders_promise;

    auto fetch_users_ready = user_list_promise.get_future();
    auto fetch_orders_ready = orders_promise.get_future();

    std::jthread user_list_thread([&](){
        std::vector<int> userList{};
        for(int i{1}; i<=5; ++i){
            userList.push_back(i);
            std::this_thread::sleep_for(std::chrono::milliseconds(100));
        }
        user_list_promise.set_value(userList);
    });

    std::jthread orders_thread([&](){
        std::vector<int> orders{};
        for(int i{1}; i<=10; ++i){
            orders.push_back(i);
            std::this_thread::sleep_for(std::chrono::milliseconds(100));
        }
        orders_promise.set_value(orders);
    });

    fetch_users_ready.wait();
    fetch_orders_ready.wait();

    auto users = fetch_users_ready.get();
    auto orders = fetch_orders_ready.get();

    std::println("Users = {}", users);
    std::println("Orders = {}", orders);
    return 0;
}
```
[Compiler Explorer](https://compiler-explorer.com/z/EqYY6MxaT)

## Shared Futures

As we saw earlier, `std::future` is only moveable, thus only one future object can refer to a particular asynchronous result. You can call `.get()` on a future only once and only one thread can do that. On the other hand, `std::shared_future` is copyable, so several shared future objects can refer to the same shared state. 

There, `std::shared_future` allows thread-safe access from different threads to the same shared state. Shared futures can be useful for sharing the result of a computationally intensive task among multiple consumers or interested parties, reducing computation. Also, they can be used to notify events or as a synchronization mechanism where multiple threads must wait for the completion of a single task. The interface of `std::shared_object` is the same as the one for `std::future`. A `shared_future` object is created using the `.share()` function on the future. 

```cpp
#include <iostream>
#include <future>
#include <thread>
#include <vector>

int main() {
    std::promise<int> starting_gun;
    std::shared_future<int> start = starting_gun.get_future().share();
    std::mutex print_mutex;

    std::vector<std::jthread> runners;
    for (int id{1}; id <= 4; ++id) {
        runners.emplace_back([start, id, &print_mutex] {
            int lanes = start.get();    // each copy may call get
            std::lock_guard<std::mutex> lock(print_mutex);
            std::cout << "runner: " << id << " is off " << "(" << lanes << " lanes)" << "\n";
        });
    }

    std::this_thread::sleep_for(std::chrono::milliseconds(200));
    starting_gun.set_value(4);  // one set_value awakes all of them

    for (auto& runner : runners) runner.join();

    // Contrast with a plain std::future: get() consumes the result
    std::promise<int> p;
    std::future<int> f = p.get_future();
    p.set_value(1);
    f.get();
    std::cout << std::boolalpha;
    std::cout << "plain future still valid after .get(): " << f.valid() << "\n";
}
```