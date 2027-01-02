---
title: "Implementing LRU Cache"
author: "`dev::author`"
date: "2026-12-21"
categories: [C++]
subcategory: "Coding Exercises"
toc: true
toc-depth: 3
---

# Introduction

A **least recently used** `LRUCache<Key,Value>` is a fixed-capacity data-structure that allows $O(1)$ constant time look-up of elements by key, and behaves just like a regular map of `{key, value}` pairs. When a new element is to be inserted into the cache, if the cache is full, the least recently used element is evicted to make room for the new element. The cache elements are ordered from most-recently used to least recently used. Both insertion and update count as a use.

## Requirements

We will implement a templated `LRUCache<Key,Value>` data-structure with the following requirements:

- `LRUCache(capacity)` - Construct a cache that holds at most capacity elements.
- `put(key, value)` - Insert or update a key-value pair. If the key already exists, overwrite the value. If the cache is at capacity and the key is new, evict the least recently used item before inserting. Both insertion and update count as a **use**.
- `get(key)` - Return `std::optional<Value>`. If the key exists, return its value and mark it as most recently used. If not found, return `std::nullopt`.
- `contains(key)` - Return `true` if the key exists, `false` otherwise. This does not count as a use and must not affect LRU order.
- `erase(key)` - Remove the key-value pair. Return `true` if found and removed, `false` otherwise.
- `size()` - Return the current number of elements.
- `capacity()` - Return the maximum capacity.

All operations must be $O(1)$ average time.

### Considerations.

- Think about which STL containers give you $O(1)$ insertion, deletion, and reordering.
- `std::list` supports $O(1)$ splice to move a node to the front without invalidating iterators.
- `std::unordered_map` gives $O(1)$ average lookup by key.

## Implementation.

The `std::unordered_map` stores its `{key,value}` pairs in a hash-table with separate chaining. We can use this to find elements by key in $O(1)$ average lookup time. It also allows to `insert` and `erase` elements in constant time. Hence, `LRUCache<Key,Value>` can internally use `std::unordered_map` to store the cache elements. We also need an auxiliary data-structure to keep track of the ordering of the elements in the cache from most-recently used to least recently used. We could use a `std::list<Key>` data-structure to maintain this ordering. 

Whenever we touch an element in the cache (`put` or `get`), the corresponding node needs to be moved to front of the `std::list<Key> mostRecentlyUsedElements_` in $O(1)$ constant time. `splice(const_iterator pos, std::list other, iterator it)` moves a node referenced by `it` in `other` list to precede the node referenced by `pos` in `this` list in $O(1)$ constant time. How do we find the node in the `std::list<Key>` corresponding to an element in the cache in constant time? The solution is to create a `CacheValue` type that stores the `Value` and the iterator to the corresponding node in the `std::list<Key>`, so our internal dictionary stores `std::pair<Key,CacheValue>`s.

```cpp
#include <list>
#include <unordered_map>
#include <cstdint>
#include <optional>
#include <cassert>

template <typename Key, typename Value>
class LRUCache {
    struct CacheValueType{
        std::list<Key>::iterator ptr_;
        Value value_;
    };  
private:
    std::list<Key> recentCacheItems_;
    std::unordered_map<Key, CacheValueType> items_{};
    size_t capacity_;

public:
    LRUCache(std::size_t capacity) 
    {
        items_.reserve(capacity);
        capacity_ = capacity;
    }

    void put(const Key& key, const Value& value) {
        if(capacity() == 0)
            return;
            
        if(!items_.contains(key)){
            // If the cache is at capacity, evict the least recently used item.
            if(size() == capacity() && capacity() > 0){
                Key leastRecentlyUsed = recentCacheItems_.back();
                recentCacheItems_.pop_back();
                items_.erase(leastRecentlyUsed);
            }
            recentCacheItems_.push_front(key);
            CacheValueType cacheValue(recentCacheItems_.begin(), value);
            items_.insert(std::make_pair(key, cacheValue));
            return;
        }

        // If the key already exists, overwrite the value
        auto map_iter = items_.find(key);
        map_iter->second.value_ = value;
        auto it = map_iter->second.ptr_;
        recentCacheItems_.splice(recentCacheItems_.begin(), recentCacheItems_, it);
    }

    std::optional<Value> get(const Key& key) {
        auto map_iter = items_.find(key);
        if(map_iter != items_.end()){
            auto it = map_iter->second.ptr_;
            recentCacheItems_.splice(recentCacheItems_.begin(), recentCacheItems_, it);
            return map_iter->second.value_;
        }

        return std::nullopt;
    }

    bool contains(const Key& key) const {
        return items_.contains(key);
    }

    bool erase(const Key& key) {
        auto map_iter = items_.find(key);
        if(map_iter != items_.end()){
            auto it = map_iter->second.ptr_;
            items_.erase(map_iter);
            recentCacheItems_.erase(it);
            return true;
        }
        return false;
    }

    std::size_t size() const {
        return items_.size();
    }

    std::size_t capacity() const {
        return capacity_;
    }
};

int main(){
    LRUCache<std::string, double> cache(3);

    // Insert some instrument prices
    cache.put("AAPL", 185.50);
    cache.put("MSFT", 378.20);
    cache.put("GOOG", 141.75);

    // Retrieve a value (marks it as most recently used)
    std::optional<double> apple = cache.get("AAPL"); // 185.50
    assert(apple.value() == 185.50);

    // Check if a key exists (does NOT affect LRU order)
    bool has_meta = cache.contains("META"); // false
    assert(!has_meta);

    // Cache is full (3/3). Inserting a new key evicts the LRU item.
    // MSFT was least recently used (GOOG was accessed via get, AAPL via get).
    cache.put("META", 505.75);
    std::optional<double> msft = cache.get("MSFT"); // std::nullopt (evicted)
    assert(!msft);

    // Update an existing key
    cache.put("AAPL", 190.00);
    std::optional<double> updated = cache.get("AAPL"); // 190.00
    assert(updated.value() == 190.00);

    // Size and capacity
    std::size_t count = cache.size();     // 3
    std::size_t cap = cache.capacity();   // 3
    assert(count == 3);
    assert(cap == 3);

    // Remove a key
    bool removed = cache.erase("GOOG");   // true
    bool again = cache.erase("GOOG");     // false (already removed)
    std::size_t after = cache.size();     // 2
    assert(after == 2);
}
```
[Compiler Explorer](https://compiler-explorer.com/z/8cGe5nh9b)