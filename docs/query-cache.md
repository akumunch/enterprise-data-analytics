# Query Caching Design

**Status: designed, not built.** It comes last on the [roadmap](../readme.md#roadmap).

## Problem Statement
Currently, if a user asks the same question twice or asks a follow-up question that requires similar data, the agent re-executes the same database queries or document searches. This wastes:
- LLM tokens (longer conversation history)
- API calls to external services
- Computational resources
- User wait time

## Solution: Query Result Caching (Safe Approach)

**Key Principle**: Cache on the **resolved query/command**, not the English question. The LLM decides what query to generate; if it generates the same query twice, the cache hits. If it generates a different query, cache correctly misses.

```text
LAYER 1: Query Result Cache (SAFE)
├── Cache by the ACTUAL RESOLVED QUERY, not question
├── Key: HASH(sql_query + tenant_id)
│    Example: HASH("SELECT * FROM orders WHERE date > 2026-01-01")
├── Value: {result_data, timestamp, row_count, schema}
├── Invalidation: TTL-based, manual refresh, or event-based on data updates
└── Hit only when: Model generates IDENTICAL sql/tool command
    
LAYER 2: Conversation Context Cache  
├── Store tool outputs + reasoning within a session
├── Key: HASH(tool_name + tool_args + tenant_id)
├── Value: {raw_output, execution_timestamp, model_analysis}
├── Scope: Only reused within same conversation thread
└── Use for: Follow-up questions that reference the same data already fetched
```

**Why Layer 3 (Semantic Similarity) is NOT included**:
- **The Problem**: Two semantically similar questions may need completely different queries:
  - "Revenue last month" → `SELECT SUM(revenue) FROM orders WHERE month = CURRENT_MONTH - 1`
  - "Revenue last quarter" → `SELECT SUM(revenue) FROM orders WHERE quarter = CURRENT_QUARTER - 1`
  - Caching by embedding similarity would silently return wrong data
- **No Safety Net**: Unlike actual tool calls, there's no execution to catch the error
- **Solution**: Let the LLM decide what query to generate. If it's identical, cache hits. If different, cache correctly misses.
- **Alternative**: If you want "related previous answers", show them as context to the model (don't auto-reuse)

```text
SAFE Cache Decision Logic:

User Question
     |
     v
Model decides: "What query/tool should I use?"
     |
     v
Model generates SQL: "SELECT ..."
     |
     v
Check cache key = HASH(sql)
     |
     +---> Cache HIT (same SQL)
     |     ├── Verify not stale (check TTL)
     |     ├── Reuse result
     |     └── Skip tool call ✓ SAFE
     |
     +---> Cache MISS (different SQL)
           ├── Execute tool
           ├── Get new result ✓ CORRECT
           ├── Store in cache with key=HASH(sql)
           └── Return to model
```

## Functional Requirements

1. **Cache Invalidation**
   - **TTL-based**: Configurable expiration (e.g., 1 hour for real-time data, 24 hours for slower-changing data)
   - **Manual**: User/admin can manually refresh or invalidate cache for a specific query
   - **Event-based**: Invalidate affected cache entries when underlying data is updated (data refresh triggers)
   - **Stale data notification**: If cache is older than data's freshness window, mark as stale and re-execute

2. **Cache Metadata**
   - Each cached result stores:
     * **Cache key**: `HASH(sql_query + tenant_id)` - uniquely identifies this query for this tenant
     * **Result**: Raw data or tool output
     * **Schema**: Column names, data types (for validation)
     * **Row count**: How many results returned
     * **Execution time**: When the query ran (for freshness)
     * **TTL**: When it expires
     * **Hit count**: How many times reused (for analytics)
     * **Tool used**: Which tool generated this (query_database, generate_chart, etc.)

3. **Cache Hit vs. Miss Decision**
   - **HIT**: Model generates the same SQL query → Verify cache is not stale → Reuse result → Skip tool call
   - **MISS**: Model generates different SQL query → Execute tool → Store in cache → Return result
   - **VERIFICATION**: Always check TTL before returning cached result; if stale, treat as miss

## Data Structure Example

```python
# Cache Entry (Safe, Query-Based)
{
    "id": "cache_abc123",
    "tenant_id": "company_xyz",
    "cache_key": "sha256_hash_of_query",  # HASH(sql_query + tenant_id)
    "sql_query": "SELECT * FROM orders WHERE date > '2026-01-01'",  # The actual query
    "tool": "query_database",
    "ttl_seconds": 3600,  # 1 hour
    "created_at": "2026-09-02T10:30:00Z",
    "expires_at": "2026-09-02T11:30:00Z",
    "is_stale": False,
    "result": {
        "schema": ["order_id", "customer_id", "total", "date"],
        "data": [
            [1001, 45, 250.00, "2026-01-02"],
            [1002, 78, 180.50, "2026-01-03"],
            ...
        ],
        "row_count": 156
    },
    "metadata": {
        "execution_time_ms": 245,
        "hit_count": 3,  # Reused 3 times
        "data_freshness": "real-time"
    }
}
```

## Agent Integration

```python
class CachedConversation(Conversation):
    def __init__(self, model, cache_manager, tenant_id, max_iterations=10):
        super().__init__(model, max_iterations)
        self.cache_manager = cache_manager
        self.tenant_id = tenant_id
    
    def ask(self, user_input: str) -> str:
        self.messages.append(HumanMessage(content=user_input))
        
        for iteration in range(self.max_iterations):
            response = self.model.invoke(self.messages)
            self.messages.append(response)
            
            if not response.tool_calls:
                return response.content  # Final answer
            
            # Process tool calls with cache awareness
            tool_messages = []
            for tool_call in response.tool_calls:
                tool_name = tool_call["name"]
                tool_args = tool_call["args"]
                tool_call_id = tool_call["id"]
                
                # Generate cache key based on actual tool + args
                cache_key = self.cache_manager.generate_key(
                    tool_name, tool_args, self.tenant_id
                )
                
                # Check cache BEFORE executing tool
                cached_result = self.cache_manager.get(cache_key)
                
                if cached_result and not cached_result.is_stale():
                    # Cache hit - reuse result
                    result = cached_result.result
                    print(f"[CACHE HIT] {tool_name}")
                else:
                    # Cache miss - execute tool
                    tool = tool_map.get(tool_name)
                    if tool is None:
                        result = f"Tool '{tool_name}' is not available."
                    else:
                        try:
                            result = tool.invoke(tool_args)
                            # Store in cache for future use
                            self.cache_manager.set(
                                cache_key, 
                                result, 
                                ttl_seconds=3600,
                                metadata={
                                    "tool": tool_name,
                                    "tenant_id": self.tenant_id
                                }
                            )
                            print(f"[CACHE MISS] {tool_name} - stored result")
                        except Exception as error:
                            result = f"Tool '{tool_name}' failed: {error}"
                
                tool_messages.append(
                    ToolMessage(
                        content=str(result),
                        tool_call_id=tool_call_id,
                    )
                )
            
            self.messages.extend(tool_messages)
        
        raise RuntimeError("The conversation has exceeded max iterations.")
```

**Key Safety Features**:
1. Cache key = `HASH(tool_name + tool_args + tenant_id)` → Only hits when exact same query/tool call
2. Stale check prevents returning outdated data
3. If cache misses, tool always executes (no silent wrong data)
4. Model decides what query to generate (no embedding-based guessing)

## Performance Metrics to Track

- Cache hit rate (%)
- Average response time (cached vs. uncached)
- Tokens saved per cached hit
- Cache invalidation frequency
- Storage used per tenant
