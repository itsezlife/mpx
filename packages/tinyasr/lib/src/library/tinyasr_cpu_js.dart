/// A page is told nothing of the cores but their number.
List<int> get $capacities => const [];

/// A page cannot choose a core.
bool get $canHold => false;

/// Unknown to a page.
Set<int> get $allowed => const {};

/// Runs [body] as it is.
T $holding<T>(Set<int> cores, T Function() body) => body();
