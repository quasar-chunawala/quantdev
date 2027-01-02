---
title: "Implementing a reader-writer lock"
author: "`dev::author`"
date: "2026-12-24"
categories: [C++]
subcategory: "Concurrency"
toc: true
toc-depth: 3
---

# Introduction.

While simple mutex-based locks are a common solution for protecting shared resources, they can be restrictive especially when there can be multiple readers that want to read data concurrently safely. A **reader-writer lock** allows more than one reader to enter the critical section and read shared data, as long as there are no writers. If a writer appears, it needs to wait as long as there is at least one reader.

Reader-writer locks enable multiple threads to read shared data concurrently while ensuring exclusive access for writers, significantly improving performance in read-heavy scenarios.

## Mutex based implementation.

Here is an implementation of a reader-writer lock using a mutex and a condition variable. In this implementation, the admission policy used is, that, if there are both readers and writers pending the acquisition of a lock, writers have a priority of pending readers.

```cpp
namespace dev 
{
    class ReaderWriterLock
    {
    public:

        unsigned ReaderLock()
        {
            std::unique_lock lck(mutex_);
            readers_ready_.wait(lck, [this](){ return !writer_flag_ && writers_waiting_count_ == 0; });
            return ++readers_;
        }

        unsigned ReaderUnlock() 
        { 
            std::lock_guard<std::mutex> guard(mutex_);
            if(--readers_){
                readers_ready_.notify_one();
            }
            else{
                writers_ready_.notify_one();
            }
            return readers_;
        }

        void WriterLock() 
        { 

            std::unique_lock lck(mutex_);
            ++pending_writers_;
            writers_ready_.wait(lck, [this](){ return !writer_flag_ && !readers_; });
            --pending_writers_;
            writer_flag_ = true;
        }

        void WriterUnlock()
        { 
            std::lock_guard<std::mutex> guard(mutex_);
            writer_flag_ = false;
            if(pending_writers_){
                writers_ready_.notify_one();
            }
            else{
                readers_ready_.notify_one();
            }
        }

    private:
        bool writer_flag_{false};
        size_t pending_writers_{0};
        size_t readers_{0};
        std::mutex mutex_{};
        std::condition_variable writers_ready_{};
        std::condition_variable readers_ready_{};
    };
}
```