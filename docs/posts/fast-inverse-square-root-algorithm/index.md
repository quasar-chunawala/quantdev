
---
title: "Quake-3 fast inverse square root algorithm"
jupyter: quantdev_pipx_kernel
author: "`dev::author`"
date: "2026-06-21"
categories: [C++]
subcategory: "Language Fundamentals"
image: "cpp.jpg"
toc: true
toc-depth: 3
---

# The Quake-3 fast inverse square root algorithm

How do you compute $\frac{1}{\sqrt{x}}$ quickly and efficiently? There's a cool piece of code found in *Quake III* source code attributed to the legendary game programmer [John Carmack](https://en.wikipedia.org/wiki/John_Carmack). It actually goes back to SGI, 3dfx and was first written in mid 1980s by Greg Walsh.

```{python}
#| echo: false
#| output: false
%load_ext jupyter_tikz
```

This code works roughly $4$ times faster than the naive `1.0/sqrt(x)`, and the maximum relative error over all floating point numbers is $0.175228$ percent. How does it work? What bit master designed such an incredible hack?

```cpp
// Fast inverse square root algorithm from Quake III Arena
float Q_rsqrt(float x){
    float xhalf = 0.5f * x;
    int i = *(int*)(&x);        // get bits for floating value
    i = 0x5f3759df - (i >> 1);  // gives an initial guess y_0
    x = *(float*)&i;            // convert bits back to float
    x = x*(1.5f - xhalf * x * x);   // Newton step, repeating increases accuracy.
}
```

## Background

This blog post assumes 32-bit architecture. In particular, the floating point representation is IEEE 754. The above code is reported to be endian-neutral. 

$32$-bit floating-point numbers are stored in the following format:

```{python}
#| echo: false
%%tikz
\begin{tikzpicture}
  \draw[] (0,0) rectangle (2,0.75) node[midway]{\textit{bit }$31$};
  \draw[] (2,0) rectangle (6,0.75) node[midway]{$30 \longleftarrow$ \textit{bits} $\longrightarrow 31$};
  \draw[] (6,0) rectangle (9,0.75) node[midway]{$22 \longleftarrow$ \textit{bits} $\longrightarrow 0$};
  \draw[] (0,0.75) rectangle (2,1.25) node[midway]{$s$};
  \draw[] (2,0.75) rectangle (6,1.25) node[midway]{$E$};
  \draw[] (6,0.75) rectangle (9,1.25) node[midway]{$M$};  
\end{tikzpicture}
```

where $s$ is a $1$-bit sign($1$ denotes negative), $E$ is an $8$-bit exponent, and $M$ is a $23$-bit mantissa. The exponent is biased by $127$ to accomodate positive and negative exponents, and the mantissa does not store the leading $1$, so think of $M$ as a binary number with the decimal point to the left, thus $M$ is a value in $I=[0,1)$. The represented value is:

$$
x = (-1)^s(1+M)2^{E-127}
$$

These bits can be viewed as the floating point representation of a real number, or thinking only of bits, as an integer. Thus, $M$ will be considered a real number in $I$ or as an integer, depending on context. $M$ as a real number is $M$ divided by $2^{23}$.

## The algorithm

The central idea is to use an iterative root solver such as Newton-Raphson and the magic constant is used to compute a good initial guess. Given the floating point value $x > 0$, we want to compute $\frac{1}{\sqrt{x}}$. We let:

$$
\begin{align*}
y &= \frac{1}{\sqrt{x}}\\
y^2 &= \frac{1}{x}\\
\frac{1}{y^2} - x &= 0
\end{align*}
$$

Thus, we set the real-value function $f$ to be:

$$
f(y) = \frac{1}{y^2} - x
$$

We are interested to find the roots of $f$. Given a suitable approximation of the root $y_n$, Newton's method gives a better one $y_{n+1}$ using:

$$
y_{n+1} = y_n - \frac{f(y_n)}{f'(y_n)}
$$

We have:

$$
\begin{align*}
f(y_n) &= \frac{1}{y_n^2} - x\\
f'(y_n) &= -\frac{2}{y_n^3}
\end{align*}
$$

Consequently,

$$
\begin{align*}
y_{n+1} &= y_n - \frac{\frac{1}{y_n^2} - x}{-\frac{2}{y_n^3}}\\
&= y_n + \frac{y_n-xy_n^3}{2}\\
&= y_n\left(\frac{3}{2}-\frac{1}{2}xy_n^2\right)
\end{align*}
$$

which corresponds to the line of code `x = x * (1.5f - xhalf * x * x)`, where `x` is the initial guess, which hereafter will be called $y_0$.

The line of code `i = 0x5f3759df - (i >> 1)` computes this initial guess $y_0$,roughly by multiplying the exponent for $x$ by $-1/2$ and then picking bits to minimize the error.

## The magic number

An excellent outline of how to pick an initial guess is described in the [Fast Inverse Square root](https://www.lomont.org/papers/2003/InvSqrt.pdf) paper, *by Chris Lomont*. I encourage you to go give it a read.

We are left with finding an initial guess. Suppose we are given a floating point value $x > 0$, corresponding to the $32$-bits

```
+---+---+---+
| 0 | E | M |
+---+---+---+
```

as above. Suppose we have a normalized real number $x$. Then, 

$$
x = (-1)^{S_x} (1 + m_x) \cdot 2^{e_x}
$$

where:

- $S_x$ is the sign bit, $0$ if $x$ is positive and $1$ if $x$ is negative.
- $E_x = e_x + B$, is the biased exponent, $B = 127$
- $M_x = m_x \times L$ where $L = 2^{23}$ ($23$-bits).

The fields are packed, left to right on a 32-bit computer.

Thus, given any real number $x$, we can look at its bits and pretend its an integer $I_x$ or a real number $x$.

$$
\begin{align*}
I_x &= E_x \cdot L + M_x \\
x = (-1)^0 2^{e_x} (1 + m_x)
\end{align*}
$$

We can therefore write:

$$
\begin{align*}
y &= \frac{1}{\sqrt{x}}\\
\log_2(y) = -\frac{1}{2}\log_2(x)
\end{align*}
$$

Also, we know that:

$$
\begin{align*}
x &= 2^{e_x}(1 + m_x)\\
\log_2(x) &= e_x + \log_2(1 + m_x) \\
&\approx e_x + m_x + \sigma
\end{align*}
$$

where $\sigma$ is a parameter chosen to fine-tune to approximation. Interpreting the floating point bit-pattern of $x$ as an integer $I_x$ yields:

$$
\begin{align*}
I_x &= E_x L + M_x \\
&= L(e_x + B) + L m_x \\
&= L(e_x + m_x + B) \\
&= L(e_x + m_x + \sigma + B - \sigma) \\
&\approx L\log_2(x) + L(B - \sigma)
\end{align*}
$$

It then appears that $I_x$ is a scaled and shifted piecewise-linear approximation $\log_2(x)$. In other words, $\log_2(x)$ can be written as:

$$
\begin{align*}
\log_2(x) \approx \frac{I_x}{L} - (B - \sigma)
\end{align*}
$$

Since $\log_2(y) = -\frac{1}{2}\log_2(x), using the approximation of logarithm obtained above:

$$
\frac{I_y}{L} - (B - \sigma) \approx -\frac{1}{2}\left(\frac{I_x}{L} - (B-\sigma)\right)
$$

Thus, an approximation of $I_y$ is:

$$
I_y \approx \frac{3}{2}(B - \sigma)L - \frac{I_x}{2}
$$

which is written in the code as the line:

```cpp
i = 0x5f3759df - (i >> 1)
```

The value of $\sigma$ used to produce the original implementation is $0.0450465$.

Using this value we get:

$$
\frac{3}{2}L(B-\sigma) = \frac{3}{2}\times 2^{23}(127 - 0.0450465) = 1597463007
$$

# References {.appendix}

- *[Jan Kadlec's blog](https://web.archive.org/web/20180709021629/http://rrrola.wz.cz/inv_sqrt.html)*.
- *[Fast Inverse Square Root](https://www.lomont.org/papers/2003/InvSqrt.pdf), Chris Lomont*