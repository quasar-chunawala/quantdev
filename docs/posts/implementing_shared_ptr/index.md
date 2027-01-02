---
title: "Implementing `std::shared_ptr`"
author: "`dev::author`"
date: "2025-04-21"
categories: [C++]
subcategory: "Resource Management"
image: "cpp.jpg"
toc: true
toc-depth: 3
---

# Introduction

A `shared_ptr<T>` is a smart pointer that model shared co-ownership of the resource semantics. Many `shared_ptr<T>` objects work together to jointly own a `T` object in memory. The object will be automatically be destroyed and its memory freed when the last `shared_ptr<T> goes out of scope.

If there are $100$ shared pointers to the same object, and if $99$ of those pointers go out of scope, the object will still be in memory. When the last shared pointer, the last owner of the resource goes out of scope, the object is destoyed and memory deallocated.

To keep track of how many shared pointers are currently referencing an object, `shared_ptr<T>` class stores some meta-data. The meta-data consists of a reference counter amongst other things.

When you first construct a shared pointer to an object `obj`, the reference count is initialized to $1$. 

```cpp
struct X{};
std::shared_ptr<X> sptr1 { new X() };   // ref-count = 1
```

Just as you can have more than $1$ raw pointers to the same object, you can have more than $1$ shared pointers to the same object by copying `sptr1`. The `shared_ptr` copy constructor is designed to increment the reference counter. The `shared_ptr` destructor is designed to decrement the reference counter.

```cpp
struct X{};
int main()
{
    std::shared_ptr<X> sptr1 { new X() };   // ref-count = 1
    {
        std::shared_ptr<X> sptr2{ sptr1 };  // ref-count = 2
        {
            std::shared_ptr<X> sptr3{ sptr2 }; // ref-count = 3
        }// ref-count = 2
    }// ref-count = 1
} // ref-count = 0, ~X() called
```

Unlike `unique_ptr<T>`, `shared_ptr<T>` objects are copyable. 

# Minimalistic `shared_ptr` implementation

Writing a homegrown version of `shared_ptr<T>` implementation is fun! You could have multiple handles (pointers) to the same shared resource(object). So, a `shared_ptr` object needs to track the reference count. The tracking is done through a *control block*. The control block holds meta-information. Since multiple `shared_ptr` share the same control block, the `shared_ptr` implementation only stores a pointer to the *control block*.

```cpp
// Write your solution here
// C++20 for C++
#include <gtest/gtest.h>
#include <cstddef>
#include <cstdint>
#include <format>
#include <initializer_list>
#include <memory>
#include <print>
#include <stdexcept>
#include <type_traits>
#include <utility>
#include <atomic>

namespace dev {
    // Type-agnostic Concept class
    struct ControlBlockBase{
        std::atomic<std::size_t> m_ref_count{1uz};
        virtual ~ControlBlockBase() = default;
    };

    // Type dependent Impl<ObjType,Deleter> implementation
    template<typename ObjType, typename Deleter>
    struct ControlBlock : ControlBlockBase{
        ControlBlock( ObjType* object_ptr, Deleter deleter)
        : m_object_ptr{ object_ptr }
        , m_deleter{ deleter }
        {}

        ~ControlBlock()
        {
            m_deleter(m_object_ptr);
        }

        ObjType* m_object_ptr;
        Deleter m_deleter;
    };

    template<typename ObjType>
    struct ControlBlockWithStorage : ControlBlockBase{
        ObjType m_object;

        template<typename... Args>
        ControlBlockWithStorage(Args&&... args) 
        : m_object{ ObjType(std::forward<Args>(args)...)}
        {}

        ~ControlBlockWithStorage() {} 
    };

    template<typename T>
    class shared_ptr{
        private:
        ControlBlockBase* m_control_block_ptr;
        T* m_raw_underlying_ptr;

        using pointer = T*;
        using const_pointer = const T*;

        public:
        // Templated constructor
        template<typename Y, typename Deleter>
        shared_ptr(Y* ptr, Deleter deleter)
        {
            if(ptr)
            {
                m_control_block_ptr = new ControlBlock<Y,Deleter>(ptr, deleter);
                m_raw_underlying_ptr = ptr;
            }
            else{
                m_control_block_ptr = nullptr;
                m_raw_underlying_ptr = nullptr;
            }
        }     

        template<typename Y>
        requires std::is_convertible_v<Y*, T*>
        explicit shared_ptr(Y* ptr)
        : shared_ptr(ptr, std::default_delete<Y>{})
        {}

        explicit shared_ptr(T* ptr)
        : shared_ptr<T>(ptr, std::default_delete<T>{})
        {}

        explicit shared_ptr(std::nullptr_t)
        : m_control_block_ptr{ nullptr }
        , m_raw_underlying_ptr{ nullptr }
        {}

        // default constructor
        shared_ptr()
        : m_raw_underlying_ptr{ nullptr }
        , m_control_block_ptr{ nullptr }
        {}

        // copy constructor
        shared_ptr(const shared_ptr<T>& other)
        : m_raw_underlying_ptr{ other.m_raw_underlying_ptr }
        , m_control_block_ptr { other.m_control_block_ptr }
        {
            auto& ref_count = m_control_block_ptr->m_ref_count;
            ref_count.fetch_add(1);
        }

        // swap
        template<typename U>
        requires std::is_convertible_v<U*, T*>
        void swap(shared_ptr<U>& other){
            std::swap(m_raw_underlying_ptr, other.m_raw_underlying_ptr);
            std::swap(m_control_block_ptr, other.m_control_block_ptr);
        }

        // copy assignment
        shared_ptr& operator=(const shared_ptr<T>& other)
        {
            shared_ptr(other).swap(*this);
            return *this;
        }

        // move constructor
        shared_ptr(shared_ptr<T>&& other)
        : m_raw_underlying_ptr{ std::exchange(other.m_raw_underlying_ptr, nullptr) }
        , m_control_block_ptr { std::exchange(other.m_control_block_ptr, nullptr) }
        {}

        // move assignment
        shared_ptr& operator=(shared_ptr&& other)
        {
            shared_ptr(std::move(other)).swap(*this);
            return *this;
        }

        pointer get(){
            return m_raw_underlying_ptr;
        }

        pointer operator->(){
            return m_raw_underlying_ptr;
        }

        T operator*(){
            return *m_raw_underlying_ptr;
        }

        T operator[](std::size_t idx){
            return m_raw_underlying_ptr[idx];
        }

        std::size_t use_count(){
            if(m_raw_underlying_ptr)
                return m_control_block_ptr->m_ref_count.load();
            else
                return 0;
        }

        bool operator==(const shared_ptr& other) const{
            return m_raw_underlying_ptr == other.m_raw_underlying_ptr;
        }

        bool operator==(std::nullptr_t) const{
            return m_raw_underlying_ptr == nullptr;
        }

        void release_resources(){
            if(m_raw_underlying_ptr)
            {
                auto& ref_count = m_control_block_ptr->m_ref_count;
                std::size_t ref_count_0 = ref_count.fetch_sub(1);
                // If ref_count_0 == 1, I am the last owner of this resource.
                if(ref_count_0 == 1)
                {
                    delete m_control_block_ptr;
                    m_raw_underlying_ptr = nullptr;
                    m_control_block_ptr = nullptr;
                }
            }
        }

        void reset_helper(){
            release_resources();
            m_control_block_ptr = nullptr;
            m_raw_underlying_ptr = nullptr;
        }
        // reset(Y*) replaces the managed object
        template<typename Y>
        void reset(Y* ptr){
            reset_helper();
            if(ptr)
            {
                m_control_block_ptr = new ControlBlock<Y,std::default_delete<Y>>(ptr, std::default_delete<Y>{});
                m_raw_underlying_ptr = ptr;
            }
        }

        template<typename Y, typename Deleter>
        void reset(Y* ptr, Deleter deleter){
            reset_helper();
            if(ptr)
            {
                m_control_block_ptr = new ControlBlock<Y,Deleter>(ptr, deleter);
                m_raw_underlying_ptr = ptr;
            }
        }
   
        ~shared_ptr(){
            release_resources();
        }

        private:
        template<typename... Args>    
        explicit shared_ptr(ControlBlockWithStorage<T>* control_block_ptr)
        : m_control_block_ptr{ control_block_ptr }
        {
            m_raw_underlying_ptr = &(control_block_ptr->m_object);
        }

        template<typename ObjType, typename... Args>
        friend shared_ptr<ObjType> make_shared(Args&&... args);
    };

    template<typename T, typename... Args>
    shared_ptr<T> make_shared(Args&&... args){
        return shared_ptr( new ControlBlockWithStorage<T>(std::forward<Args>(args)...) );
    }

    template<typename T>
    shared_ptr(T*) -> shared_ptr<T>;

    template<typename T, typename Deleter>
    shared_ptr(T*, Deleter) -> shared_ptr<T>;

}  // namespace dev

TEST(SharedPtrTest, DefaultConstructorTest) {
    dev::shared_ptr<void> ptr1;
    EXPECT_EQ(ptr1, nullptr);
}

TEST(SharedPtrTest, ConstructorWithRawPtr){
    // Contructor that takes T* 
    int* raw_ptr = new int(42);
    dev::shared_ptr<int> ptr1(raw_ptr);
    
    EXPECT_EQ(*ptr1, 42);
    EXPECT_EQ(ptr1.get(), raw_ptr);

    dev::shared_ptr<int> ptr2{ new int(17) };
    EXPECT_EQ(*ptr2, 17);
    EXPECT_NE(ptr2.get(), nullptr);

    dev::shared_ptr<void> ptr3{ nullptr };
    EXPECT_EQ(ptr3, nullptr);
}

TEST(SharedPtrTest, RefCountingTest){
    int* raw_ptr = new int(42);
    {
        dev::shared_ptr ptr1(raw_ptr);
        EXPECT_EQ(ptr1.use_count(), 1);
        {
            dev::shared_ptr ptr2 = ptr1;
            EXPECT_EQ(ptr1.use_count(), 2);
            {
                dev::shared_ptr ptr3 = ptr2;
                EXPECT_EQ(ptr1.use_count(), 3);
            }
            EXPECT_EQ(ptr1.use_count(), 2);
        }
        EXPECT_EQ(ptr1.use_count(), 1);
    }
}


TEST(SharedPtrTest, CopyConstructorTest){
    /* Copy constructor */
    int* raw_ptr = new int(42);
    dev::shared_ptr<int> p1(raw_ptr);

    dev::shared_ptr<int> p2 = p1;
    EXPECT_EQ(*p2 == 42, true);
    EXPECT_EQ(p2.get(), raw_ptr);
    EXPECT_EQ(p1.use_count(), 2);
}

TEST(SharedPtrTest, MoveConstructorTest){
    /* Move constructor*/
    dev::shared_ptr<int> ptr1(new int(28));
    EXPECT_EQ(*ptr1, 28);
    EXPECT_EQ(ptr1.use_count(), 1);

    dev::shared_ptr<int> ptr2 = std::move(ptr1);
    EXPECT_EQ(*ptr2, 28);
    EXPECT_EQ(ptr2.use_count(), 1);
    EXPECT_EQ(ptr1, nullptr);
    EXPECT_EQ(ptr1.use_count(), 0);

    dev::shared_ptr<int> ptr3 = std::move(ptr2);
    EXPECT_EQ(*ptr3, 28);
    EXPECT_EQ(ptr3.use_count(), 1);
    EXPECT_EQ(ptr2, nullptr);
    EXPECT_EQ(ptr2.use_count(), 0);
    
}

TEST(SharedPtrTest, CopyAssignmentTest){
    /* Copy Assignment */
    dev::shared_ptr<double> p1(new double(2.71828));
    dev::shared_ptr<double> p2(new double(3.14159));
    dev::shared_ptr p3{p1};
    dev::shared_ptr p4{p1};
    
    EXPECT_EQ(p1.use_count(), 3);
    EXPECT_EQ(p2.use_count(), 1);
    p1 = p2;

    EXPECT_EQ(p1.get(), p2.get());
    EXPECT_EQ(p1.use_count(), 2);
    EXPECT_EQ(*p1, *p2);
}

TEST(SharedPtrTest, MoveAssignmentTest){
    /* Move Assignment */
    dev::shared_ptr<int> p1(new int(42));
    dev::shared_ptr<int> p2(new int(28));
    p2 = std::move(p1);
    EXPECT_NE(p2.get(), nullptr);
    EXPECT_EQ(*p2, 42);
    EXPECT_EQ(p1, nullptr);
    EXPECT_EQ(p1.use_count(), 0);
}

/* swap() : swap the managed objects */
TEST(SharedPtrTest, SwapTest){
    int* first = new int(42);
    int* second = new int(17);

    dev::shared_ptr<int> p1(first);
    dev::shared_ptr<int> p2(second);

    p1.swap(p2);

    EXPECT_EQ(p2.get() == first && p1.get() == second, true);
    EXPECT_EQ(((*p1) == 17) && ((*p2) == 42), true);
}

// Observers
/* get() : Returns a pointer to the 
    managed object or nullptr*/
TEST(SharedPtrTest, GetTest){
    double* resource = new double(0.50);
    dev::shared_ptr p(resource);

    EXPECT_EQ(p.get(), resource);
    EXPECT_EQ(*(p.get()) , 0.50);
}

// Pointer-like functions
TEST(SharedPtrTest, IndirectionOperatorTest) {
    /* indirection operator* to dereference pointer to 
    managed object, member access operator -> 
    to call member function*/
    struct X {
        int _n;

        X() = default;
        X(int n) : _n{n} {}
        ~X() = default;
        int foo() { return _n; }
    };

    dev::shared_ptr<X> ptr(new X(10));
    EXPECT_EQ((*ptr)._n, 10);
    EXPECT_EQ(ptr->foo(), 10);
}

// reset the managed pointer
TEST(SharedPtrTest, ResetPointerTest){
    struct Resource{};
    Resource* resource_ptr = new Resource();
    dev::shared_ptr<Resource> ptr1(resource_ptr);
    dev::shared_ptr ptr2{ ptr1 };
    dev::shared_ptr ptr3{ ptr1 };
    EXPECT_EQ(ptr1.get(), resource_ptr);
    EXPECT_EQ(ptr1.use_count(), 3);

    ptr1.reset(new Resource());
    EXPECT_NE(ptr1.get(), resource_ptr);
    EXPECT_EQ(ptr1.use_count(), 1);
    EXPECT_EQ(ptr2.get(), resource_ptr);
    EXPECT_EQ(ptr2.use_count(), 2);
}

TEST(SharedPtrTest, MakeSharedTest){
    struct OptionQuote{
        std::pair<std::string, std::string> underlying;
        double strike;
        double expiry;
        double implied_vol;
    };

    dev::shared_ptr<OptionQuote> quote_ptr = dev::make_shared<OptionQuote>(std::make_pair("USD", "JPY"), 100.0, 1.0, 0.25);
    EXPECT_NE(quote_ptr, nullptr);
    EXPECT_EQ(quote_ptr->strike, 100.0);
    EXPECT_EQ(quote_ptr->expiry, 1.0);
    EXPECT_EQ(quote_ptr->implied_vol, 0.25);
    EXPECT_EQ(quote_ptr->underlying, std::make_pair("USD", "JPY"));
}

int main(int argc, char** argv) {
    ::testing::InitGoogleTest(&argc, argv);
    return RUN_ALL_TESTS();
}
```
[Compiler Explorer](https://compiler-explorer.com/z/hqE8vszMo)

You can play around the code files, build the project and run unit tests for this (naive) toy-implementation of `shared_ptr` by cloning my [GitHub repo](https://github.com/quasar-chunawala/interview_data_structures).

# References {.appendix}

- [C++ Memory Management](https://www.amazon.com/Memory-Management-leaner-memory-management-techniques/dp/1805129805) by Patrice Roy.



