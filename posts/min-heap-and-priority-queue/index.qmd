---
title: "Min-heap and `std::priority_queue`"
author: "`dev::author`"
date: "2026-12-16"
categories: [C++]
subcategory: "Standard Library Internals"
toc: true
toc-depth: 3
---

# Introduction

The *binary heap* data-structure is an array object that we can view as a nearly complete binary tree. Each node of the tree corresponds to an element of the array. The tree is completely filled on all levels except possibly the lowest, which is filled from the left upto a point. The binary heap interface has a non-static member function `.heap_size()` which represents how many elements in the heap are stored within the array. That is, `a[0...heap_size()-1]` represents the valid range of elements, where `0 <= a.heap_size() <= n`. 

The root of the tree is `a[0]`, and given the index `i` of a node, there is a simple way to compute the indices of the `left`, `right` and `parent`.

```cpp
size_t parent(size_t i){
    return static_cast<size_t>((i-1) >> 1);
}

size_t left(size_t i){
    return (i << 1) + 1;
}

size_t right(size_t i){
    return (i << 1) + 2;
}
```

There are two kinds of binary heaps: max-heaps and min-heaps. In both kinds of heaps, the values in the nodes satisfy a *heap property*, the specifics of which depend on the kind of heap. In a *max-heap*, the *max-heap property* is that for every node *i* other than the root,

$$
\texttt{a[parent(i)]} \ge \texttt{a[i]}
$$

that is, the value of the node is at most the value of its parent. Thus, the largest element in a max-heap is stored at the root, and the subtree rooted at the node contains elements no larger than the node itself. A *min-heap* is organized the opposite way: the *min-heap property* is that for every node $i$ other than the root, 


$$
\texttt{a[parent(i)]} \le \texttt{a[i]}
$$

Min-heaps are commonly used to implement priority queues. Viewing the heap as a tree, we define the *height* of a node in a heap to be the number of edges on the longest simple downward path from the node to the leaf, and we define the height of the heap to be the height of its root. Since a heap of $n$ elements is based on a complete binary tree, its height is $O(\log_2 n)$. As we'll see, the basic operations on heaps run in time at most proportional to the height of the tree and thus take $O(\log_2 n)$ time. 

## Maintaining the heap property

