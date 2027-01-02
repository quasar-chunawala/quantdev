---
title: "Implementing a bump allocator"
author: "`dev::author`"
date: "2026-12-15"
categories: [C++]
subcategory: "Resource Management"
toc: true
toc-depth: 3
---

# Introduction.

A linear bump allocator is one of the simplest allocators. As the name suggests, memory is allocated linearly. At setup time, the allocator requests a large contigous buffer of a fixed `capacity` from the OS. Hence, a system call to the OS memory manager is made only once, and memory requests will be serviced and chunks are handed out to the client from this buffer. The allocator's logic only requires an offset / `free_region_` pointer to state the the end of the last allocation in the buffer. Every time the user invokes `allocate(size_t requested_capacity)`, a chunk of memory of `requested_capacity` is reserved from the buffer and the `free_region_` pointer is bumped up to point to end of the allocation. 

The `deallocate(std::byte* storage)` takes the memory address of the chunk to be freed and marks the region as free. 

The memory of freed chunks is not reclaimed or reused. New chunks are always handed out from `[free_region,capacity)`

The allocator releases the backing buffer to the OS, at once, when it is destructed.

## Implementation.

```cpp

// DO NOT CHANGE THIS STRUCT.
struct ChunkHeader {
    const static inline size_t HeaderMagicId = std::numeric_limits<size_t>::max();
    size_t Size{ HeaderMagicId };
    size_t Magic{ HeaderMagicId };
};

class Allocator {
public:
    explicit Allocator(size_t capacity)
    : max_capacity_{ 0uz }
    , begin_{nullptr}
    , free_region_{nullptr}
    {
        std::byte* raw_memory = static_cast<std::byte*>(::operator new(capacity, std::align_val_t(alignof(ChunkHeader))));
        begin_ = raw_memory;
        free_region_ = raw_memory;
        max_capacity_ = capacity;
    }

    Allocator(size_t capacity, std::byte* allocated)
    : max_capacity_{ capacity }
    , begin_{allocated}
    , free_region_{allocated}
    {
        
    }

    ~Allocator(){
        ::operator delete(begin_, std::align_val_t{alignof(ChunkHeader)});
    }

    Allocator(const Allocator&) = delete;
    void operator=(const Allocator&) = delete;
    Allocator(Allocator&&) = delete;
    void operator=(const Allocator&&) = delete;

    std::byte* Allocate(size_t capacity, size_t align = sizeof(void*)) {
        if(capacity == 0)
            return nullptr;

        if(capacity + std::distance(begin_, free_region_) > max_capacity() ){
            throw std::bad_alloc();
        }
        
        size_t max_align = std::max<size_t>(alignof(ChunkHeader), align);
        uint64_t free_storage = reinterpret_cast<uint64_t>(free_region_);
        if(free_storage & (max_align - 1)){
            free_storage = (free_storage + max_align - 1) & ~(max_align - 1);
            std::byte* aligned_region = reinterpret_cast<std::byte*>(free_storage);
            free_region_ = aligned_region;
        }
        
        new (free_region_) ChunkHeader(capacity, ChunkHeader::HeaderMagicId);
        std::byte* allocated_region_ptr = free_region_ + sizeof(ChunkHeader);
        // Bump free_region_
        free_region_ += sizeof(ChunkHeader) + capacity;
        return allocated_region_ptr;
    }

    void Deallocate(std::byte* memory_to_deallocate) {
        if(max_capacity_ == 0 || memory_to_deallocate == nullptr)
            return;

        if(memory_to_deallocate < begin_ || memory_to_deallocate >= free_region_){
            throw std::bad_alloc();
        }

        ChunkHeader* chunk_header_ptr = reinterpret_cast<ChunkHeader*>(memory_to_deallocate - sizeof(ChunkHeader));
        if(chunk_header_ptr->Magic != ChunkHeader::HeaderMagicId){
            throw std::bad_alloc();
        }

        chunk_header_ptr->Size = 0;
        chunk_header_ptr->Magic = 0;
    }

    size_t max_capacity(){
        return max_capacity_;
    }

    std::byte* begin_;
    std::byte* free_region_;
    std::size_t max_capacity_;
};
```