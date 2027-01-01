---
title: "Multi-level page tables"
author: "`dev::author`"
date: "2026-12-18"
categories: [OS]
toc: true
toc-depth: 3
jupyter: quantdev_pipx_kernel
---

# Introduction

Page tables can be too big and consume too much memory. Let's start out with a linear page table. Linear page tables can get pretty big. Assume again a $32$-bit address space ($2^{32}$ bytes), with $4$ KB ($2^{12}$ bytes) pages and a $4$-byte page table entry. A virtual address space thus has roughly one million virtual pages in it ($2^{32} / 2^{12} = 2^{20}$); multiply by the page-table entry size and we see that our page table is $4$MB in size. Recall also: we usually have one page table *for every process* in the system. With a hundred active processes(not uncommon for a modern OS), we will be allocating hundreds of megabytes of memory just for page tables. As a result, we are in search of some techniques to reduce this heavy burden. 

## Simpler solution: Bigger pages.

We could reduce the size of the page table in one simple way: use bigger pages. Take our $32$-bit address space again, but this time assume $16$ KB pages. We thus have an $18$-bit VPN plus a $14$-bit offset. Assuming the same size for each PTE ($4$ bytes), we now have $2^{18}$ entries in our linear page table and thus a total size of $1$ MB per page table, a factor of four reduction in the size of the page table(not surprisingly, the reduction exactly mirrors the factor of four increase in the page size). 

The major problem with this approach, however is, that big pages lead to waste within each page, a problem known as internal fragmentation (as the waste is internal to the unit of allocation). Applications thus end up allocating pages, but only using little bits and pieces of each, and the physical memory quickly fills up with overly large pages. Thus, most systems use relatively small pages in the common case.

## Multi-level page tables.

The basic idea behind a **multi-level page table** is simple. It turns the linear page table into something like a tree. First, we chop up the page table into page-sized units; then if an entire page of page-table entries(PTEs) is invalid, don't allocate that page of the page table at all. To track whether a page of a page-table is valid (and if valid, where it is in the memory), use a new structure called **page directory**. The page directory thus either can be used to tell you where a page of the page table is, or that the entire page of the page table contains no valid pages.

Recall, why the page table has a **valid bit**. A **valid bit** is commonly used to indicate whether the particular translation is valid. For example, when the program starts running, it will have the code section and heap at one end of its virtual address space and the stack at the other. All the unused space in between will be marked **invalid**, and if a process tries to access such memory, it will generate a trap to the OS, which will likely terminate that process. Thus, the valid bit is crucial for supporting a *sparse* address space; by simply marking all the unused pages in the virtual address space invalid, we remove the need to allocate physical frames for those pages and thus save a great deal of memory. 

The figure below shows the multi-level page table. The page directory marks just two pages of the page table as valid(the first and the last), just those two pages of the page table reside in memory. And thus, we can see one way to visualize what a multi-level page table is doing: it just makes parts of the linear page table disappear (freeing those frames for other uses), and tracks which pages of the page table are allocated.

The **page directory** in a simple two-level table, contains one entry per page of the page-table. It consists of a number of **page directory entries(PDE)**. A PDE(minimally) has a **valid bit** and a **page frame number**(PFN), similar to a PTE. However, as hinted above, the meaning of this valid bit is slightly different. If the PDE entry is valid, it means that in atleast one PTE on the page of the page table pointed to by this PDE, the valid bit is set to one. If the PDE entry is not valid, the rest of the PDE is not defined. 

Multi-level page tables have some obvious advantages. The multi-level page table only allocates page-table space in proportion to the amount of virtual address space you are actually using; thus it is generally compact and supports sparse address spaces.

If carefully constructed, each portion of the page table fits neatly within a page, making it easier to manage memory; the OS can simply grab the next free page when it needs to allocate or grow the table. Contrast this to a simple(non-paged) linear page table, which is just an array of PTEs indexed by the VPN; with such a structure, the entire page table must reside contiguously in physical memory. For a large page table (say $4$ MB), finding such a large chunk of unused contiguous free physical memory can be quite a challenge. With a multi-level structure, we add a **level of indirection** through the use of the page directory, which points to pieces of the page table; that indirection allows us to place page-table pages wherever we would like in physical memory.

There is a cost to multi-level tables; on a TLB miss, two loads from memory will be required get the right translation information from the page table (one for the page directory and one for the PTE itself), in contrast to just one load with a linear page table. Thus, the multi-level page table is a small example of a **time-space trade-off**. We wanted smaller tables(and got them), but not for free; although in the common case(TLB hit), performance is obviously identical, a TLB miss suffers from a higher cost with this small table. 

