import 'prep_types.dart';

/// A ready-made study track: modules, each a list of items. An item that
/// starts with "P:" is a project, "A:" an assessment and "M:" a milestone.
class TrackTemplate {
  const TrackTemplate(this.key, this.name, this.iconKey, this.description, this.modules);

  final String key;
  final String name;
  final String iconKey;
  final String description;
  final List<ModuleTemplate> modules;

  int get itemCount => modules.fold(0, (n, m) => n + m.items.length);
}

class ModuleTemplate {
  const ModuleTemplate(this.title, this.items);

  final String title;
  final List<String> items;
}

/// "P: Book API" → ("Book API", project).
(String, LessonKind) templateItem(String item) {
  if (item.length > 3 && item[1] == ':') {
    final kind = switch (item[0]) {
      'P' => LessonKind.project,
      'A' => LessonKind.assessment,
      'M' => LessonKind.milestone,
      _ => null,
    };
    if (kind != null) return (item.substring(2).trim(), kind);
  }
  return (item, LessonKind.lesson);
}

TrackTemplate? templateByKey(String? key) => trackTemplates.where((t) => t.key == key).firstOrNull;

/// From Go fundamentals to backend engineering with Gin and GORM, ending in
/// a real project and a post about the journey.
const goBackendTrack = TrackTemplate('go', 'Go backend', 'go',
    'Fundamentals, internals, concurrency, Gin, GORM and backend interviews, with a project in every stage.', [
  ModuleTemplate('Go basics refresher', [
    'Go program structure',
    'Variables',
    'Constants',
    'Data types',
    'Zero values',
    'Scope and variable shadowing',
    'If / else',
    'Switch',
    'Loops',
    'Functions',
    'Multiple return values',
    'Basic error handling',
    'A: Module 1 practical assessment: employee management CLI',
  ]),
  ModuleTemplate('Collections & structs', [
    'Arrays',
    'Slices basics',
    'Slice internals & memory deep dive',
    'Maps',
    'Structs (deeper understanding)',
    'Methods',
    'Struct embedding',
    'Struct tags & JSON',
    'P: Practical project: student records CLI with JSON',
    'A: Module revision, interview questions, coding problems and assessment',
  ]),
  ModuleTemplate('Pointers, interfaces & the type system', [
    'Pointers and pointer semantics',
    'Pass-by-value in Go',
    'Struct and pointer receivers',
    'Interfaces and implicit implementation',
    'Empty interface / any',
    'Type assertions and type switches',
    'Interface internals and practical design',
    'Nil interface vs typed nil',
    'Composition and dependency inversion',
    'Generics: type parameters and constraints',
    'P: Logger interface with file and console versions, plus mocks for tests',
    'A: Module 3 assessment',
  ]),
  ModuleTemplate('Errors, packages & project structure', [
    'The error interface',
    'errors.New and fmt.Errorf',
    'Wrapping and unwrapping errors',
    'errors.Is and errors.As',
    'Custom errors',
    'defer, panic and recover',
    'Packages and visibility',
    'Modules, go.mod and go.sum',
    'Project layout and configuration',
    'A: Module 4 assessment',
  ]),
  ModuleTemplate('Concurrency', [
    'Goroutines',
    'Scheduler basics and mental model',
    'Channels and channel directions',
    'Buffered vs unbuffered channels',
    'select',
    'sync.WaitGroup',
    'Mutexes and RWMutex',
    'Atomics',
    'Context cancellation and deadlines',
    'Race conditions and go test -race',
    'Worker pools and concurrency patterns',
    'Goroutine leaks and deadlocks',
    'P: Concurrent downloader with a worker pool',
    'A: Module 5 assessment',
  ]),
  ModuleTemplate('Runtime, memory & performance', [
    'Stack and heap',
    'Escape analysis',
    'Garbage collector basics',
    'Allocation behaviour',
    'Benchmarking',
    'Profiling with pprof',
    'Performance and memory optimisation',
    'Compiler and toolchain basics',
    'Reflection with reflect',
    'Effective Go idioms',
    'A: Module 6 assessment',
  ]),
  ModuleTemplate('Standard library & backend Go', [
    'net/http',
    'JSON encoding and decoding',
    'Context in servers',
    'Time',
    'Logging',
    'File I/O',
    'Testing, table-driven tests and httptest',
    'SQL and database fundamentals',
    'Middleware',
    'Configuration and graceful shutdown',
    'A: Module 7 assessment',
  ]),
  ModuleTemplate('Gin framework', [
    'Routing, path and query parameters',
    'Handlers',
    'Gin context',
    'Binding and validation',
    'Middleware in Gin',
    'Error responses',
    'Authentication and authorization patterns',
    'Project structure',
    'Testing Gin APIs',
    'P: Book CRUD API, tested with Postman',
    'A: Module 8 assessment',
  ]),
  ModuleTemplate('GORM & database engineering', [
    'Models and conventions',
    'CRUD in depth',
    'Associations and relationships',
    'Preload vs Joins',
    'Transactions',
    'Hooks',
    'Scopes and soft delete',
    'Migrations',
    'Indexes and query performance',
    'SQL injection and safe queries',
    'The N+1 query problem',
    'Repository and service patterns',
    'P: GORM in the Book API with an author–book relationship',
    'A: Module 9 assessment',
  ]),
  ModuleTemplate('Backend engineering & interview prep', [
    'REST API design',
    'Authentication and authorization',
    'Pagination, filtering and sorting',
    'Caching',
    'Kafka and event-driven concepts',
    'Docker and deployment',
    'Observability and logging',
    'Testing strategy',
    'System design for backend interviews',
    'Go coding interview problems',
    'Resume, project discussion and mock interviews',
    "P: Final project: OjasTrack's Go backend (sync, export, auth)",
    'M: LinkedIn post about the learning journey',
  ]),
]);

const trackTemplates = <TrackTemplate>[
  goBackendTrack,
  TrackTemplate('dsa', 'DSA in Go', 'dsa', 'The patterns behind most coding rounds, practised in Go.', [
    ModuleTemplate('Foundations', ['Big-O and complexity', 'Arrays and strings in Go', 'Hashing with maps and sets', 'Recursion']),
    ModuleTemplate('Core patterns', [
      'Two pointers',
      'Sliding window',
      'Prefix sums',
      'Binary search',
      'Sorting and custom comparators',
      'Stack and monotonic stack',
      'Queue and deque',
    ]),
    ModuleTemplate('Linked lists', ['Linked list basics', 'Fast and slow pointers', 'Reversal and merging']),
    ModuleTemplate('Trees', [
      'Binary tree traversals',
      'BFS and level order',
      'Binary search trees',
      'Lowest common ancestor and path problems',
      'Tries',
    ]),
    ModuleTemplate('Heaps, intervals & greedy', [
      'container/heap in Go',
      'Top-K and k-way merge',
      'Merging and scheduling intervals',
      'Greedy choices',
    ]),
    ModuleTemplate('Graphs', ['Graph representations', 'BFS and DFS on grids', 'Topological sort', 'Union-find', 'Dijkstra']),
    ModuleTemplate('Dynamic programming & backtracking', [
      '1D dynamic programming',
      '2D dynamic programming and grids',
      'Knapsack',
      'String DP: LCS and edit distance',
      'Backtracking',
    ]),
    ModuleTemplate('Interview practice', ['A: Timed set: two mediums in 45 minutes', 'A: Mock coding interview']),
  ]),
  TrackTemplate('sql', 'SQL & PostgreSQL', 'sql', 'Querying, schema design, indexes and transactions.', [
    ModuleTemplate('Querying', [
      'SELECT, WHERE and ORDER BY',
      'Joins: inner, left and self',
      'GROUP BY and HAVING',
      'Subqueries and CTEs',
      'Window functions',
    ]),
    ModuleTemplate('Schema design', ['Normalization', 'Keys and constraints', 'One-to-many and many-to-many']),
    ModuleTemplate('Performance', [
      'Indexes: B-tree, composite and covering',
      'EXPLAIN ANALYZE',
      'Query optimisation',
      'N+1 queries and batching',
    ]),
    ModuleTemplate('Transactions', ['ACID', 'Isolation levels', 'Locks and deadlocks', 'MVCC in PostgreSQL']),
    ModuleTemplate('Operations', [
      'Migrations',
      'Connection pooling',
      'Backups and replication basics',
      'P: Design and index a schema for a real app',
    ]),
  ]),
  TrackTemplate('design', 'System design', 'design', 'Building blocks and classic designs for backend interviews.', [
    ModuleTemplate('Fundamentals', [
      'Scaling: vertical and horizontal',
      'Load balancing',
      'Caching strategies',
      'CDNs',
      'SQL vs NoSQL',
      'Replication and sharding',
      'CAP and consistency models',
      'Message queues',
      'Rate limiting',
      'Idempotency and retries',
    ]),
    ModuleTemplate('Building blocks', [
      'API gateway',
      'Consistent hashing',
      'Unique ID generation',
      'Search and indexing basics',
      'Observability: logs, metrics and traces',
    ]),
    ModuleTemplate('Classic designs', [
      'URL shortener',
      'Rate limiter',
      'Notification system',
      'Chat system',
      'News feed',
      'File storage',
      'Payment system basics',
    ]),
    ModuleTemplate('Practice', [
      'A framework: requirements, estimates, design, deep dive',
      'A: Mock design interview',
    ]),
  ]),
  TrackTemplate('docker', 'Docker & Kubernetes', 'docker', 'Containers, orchestration and shipping Go services.', [
    ModuleTemplate('Docker', [
      'Containers vs virtual machines',
      'Images and Dockerfiles',
      'Multi-stage builds for Go',
      'Volumes and networking',
      'Docker Compose',
    ]),
    ModuleTemplate('Kubernetes', [
      'Pods, Deployments and Services',
      'ConfigMaps and Secrets',
      'Ingress',
      'Health checks and probes',
      'Scaling and rolling updates',
      'Helm basics',
    ]),
    ModuleTemplate('Delivery', ['CI/CD with GitHub Actions', 'P: Containerise and deploy a Go API']),
  ]),
  TrackTemplate('kafka', 'Redis & Kafka', 'kafka', 'Caching and event streaming from Go.', [
    ModuleTemplate('Redis', [
      'Data types',
      'Caching patterns: cache-aside and write-through',
      'Expiry and eviction',
      'Distributed locks',
      'Pub/Sub and streams',
      'Redis from Go',
    ]),
    ModuleTemplate('Kafka', [
      'Topics, partitions and offsets',
      'Producers and consumers',
      'Consumer groups',
      'Delivery guarantees',
      'Ordering and keys',
      'Kafka from Go',
      'P: An event-driven service with Kafka',
    ]),
  ]),
  TrackTemplate('grpc', 'Microservices & gRPC', 'grpc', 'Service boundaries, communication and gRPC in Go.', [
    ModuleTemplate('Microservices', [
      'Monolith vs microservices',
      'Service boundaries',
      'Communication between services',
      'Service discovery',
      'Circuit breakers and retries',
      'Distributed transactions and sagas',
    ]),
    ModuleTemplate('gRPC', [
      'Protocol Buffers',
      'gRPC services in Go',
      'Streaming RPCs',
      'Interceptors',
      'Errors and deadlines',
      'P: Split a service and connect it with gRPC',
    ]),
  ]),
  TrackTemplate('talk', 'Behavioral & resume', 'talk', 'Your story, STAR answers and the conversation around an offer.', [
    ModuleTemplate('Your story', [
      'Tell me about yourself',
      'Resume walkthrough',
      'Project deep dive: architecture and trade-offs',
    ]),
    ModuleTemplate('STAR stories', [
      'A challenging bug',
      'A disagreement in a team',
      'Ownership beyond your task',
      'A failure and what you learned',
      'Mentoring or leading',
    ]),
    ModuleTemplate('Interview day', [
      'Questions to ask the interviewer',
      'Salary and notice-period conversations',
      'A: Mock HR round',
    ]),
  ]),
];
