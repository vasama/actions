#include <cstdio>

namespace sample {

static int helper(int const x)
{
	return x + 1;
}

int never_called(int const x)
{
	int y = x * 2;
	y += 3;
	return y;
}

template<typename T>
T twice(T const value)
{
	return value + value;
}

struct widget
{
	int m_value = 0;

	explicit operator bool() const
	{
		return m_value != 0;
	}

	bool operator<(widget const& other) const
	{
		return m_value < other.m_value;
	}

	int get() const
	{
		return m_value;
	}
};

int branches(int const x)
{
	if (x > 0)
	{
		return 1;
	}

	if (x < -100)
	{
		std::puts("very negative");
		std::puts("really");
		return static_cast<int>(twice(-1.5));
	}

	return x == 0 && x != 5 ? 0 : -1;
}

} // namespace sample

int main()
{
	auto const lambda = [](int const v) { return v * 3; };
	auto const unused = [](int const v) { return v - 3; };
	(void)unused;

	sample::widget const w{ 1 };
	int total = sample::helper(1) + sample::twice(2) + lambda(1) + w.get();
	total += sample::branches(1) + sample::branches(0);

	if (static_cast<bool>(w) && total > 1000)
	{
		total = 0;
	}

	return total == 0 ? 1 : 0;
}
