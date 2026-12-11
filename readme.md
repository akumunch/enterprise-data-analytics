# Enterprise Data Analyst Agent

## Overview

An AI-powered enterprise data analyst that allows users to ask questions about company data using natural language.

The agent can reason about a user's question, select the appropriate tools, retrieve information, analyze the results, and provide a final answer.

## Current Iteration (Implemented)

The current iteration is a command-line, tool-calling agent. It uses a Google Generative AI chat model configured through the `MODEL` environment variable and exposes three tools:

* `query_database` executes read-only SELECT queries against the Northwind database with safety validation.
* `generate_chart` creates line or bar charts from SQL query results and saves them as PNG files.
* `search_documents` retrieves relevant chunks from a client's ingested PDF documents (RAG) using a Chroma vector store.

The conversation stores its message history and allows up to 10 model/tool iterations for each question. A system prompt ([src/prompts.py](src/prompts.py)) restricts the agent to answering only from tool results, not from general knowledge. Enterprise data platforms, multi-tenant upload, and caching are part of the target architecture, but are not implemented yet.

### Current Iteration Architecture

```text
Command Line Interface
      |  user input and final output
      v
Conversation
      |  message history and iteration limit (10)
      v
Google Generative AI Model
      |  tool calls or final response
      v
Tool Dispatcher / Tool Map
      |
      +--------------------+--------------------+
      |                    |                    |
      v                    v                    v
query_database       generate_chart      search_documents
src/tools/           src/tools/          src/tools/
sql_tools.py         analysis_tools.py   rag_tools.py
      |                    |                    |
      v                    v                    v
Northwind DB         PNG charts          Chroma vector store
                     (charts/)           (chroma_db/, one
                                         collection per client)
                                                ^
                                                |
                                         ingest_pdf (company_policy.pdf)
```

### Current Iteration Flow

1. On startup, `ingest_pdf` loads `company_policy.pdf` for the client. It is skipped if the client's collection already has documents.
2. The CLI accepts a user question and adds it to the conversation as a `HumanMessage`.
3. The tool-capable model receives the conversation history.
4. If the model returns no tool calls, its response is returned as the final answer.
5. If the model requests tools, the dispatcher looks up and invokes each requested tool.
6. Each tool result is added to the conversation as a `ToolMessage`.
7. The model is invoked again with the updated history, repeating until it returns a final answer.
8. The conversation stops with an error if the 10-iteration limit is exceeded; tool and conversation errors are surfaced by the CLI.

### Implemented Tools

#### 1. `query_database` (src/tools/sql_tools.py)
Executes read-only SELECT queries against the Northwind database with comprehensive safety validation:
* Enforces SELECT-only queries
* Blocks destructive operations (DROP, DELETE, UPDATE, INSERT, ALTER, TRUNCATE, etc.)
* Returns query results as formatted text
* Handles database errors gracefully

Available tables: categories, customers, employees, orders, order_details, products, suppliers, and more.

#### 2. `generate_chart` (src/tools/analysis_tools.py)
Creates data visualizations from SQL query results:
* Supports line charts and bar charts
* Accepts SQL query, chart type, X/Y column names, and title
* Uses pandas for data handling and matplotlib for rendering
* Automatically generates unique PNG filenames
* Saves charts to the `charts/` directory
* Validates columns and data before rendering

#### 3. `search_documents` (src/tools/rag_tools.py)
Retrieval-augmented search over a client's documents:
* `ingest_pdf` loads a PDF, splits it into chunks (800 characters, 150 overlap), embeds them with `gemini-embedding-001`, and stores them in Chroma
* Each client gets a separate collection (`docs_<client_id>`) so documents are physically isolated per client
* Ingestion is skipped if the collection already exists, and embeds in batches of 90 with a 60s pause to stay under the Gemini free-tier limit (100 embed requests/minute)
* `search_documents` returns the top 6 most similar chunks; the model only ever sees these chunks, never the raw PDF

See [docs/lessons-learned.md](docs/lessons-learned.md) for issues hit while building these tools.

## Evaluation

The agent is scored on **execution accuracy**: its last SQL query and a reference query are both run, and the result rows are compared. Row order and column order are ignored, numbers may differ by up to 0.011, and extra columns count as a fail.

| Question set | Score | Runs |
|---|---|---|
| Development ([golden.json](evals/golden.json)) | 21/22 | 1 |
| Held-out ([holdout.json](evals/holdout.json)) | 10/10 | 2 |

Model: `gemini-3.5-flash-lite`.

How to read these numbers:

* The system prompt was improved using failures from the development set (17/22 to 21/22). The held-out questions were added afterwards, and the prompt was not changed for them.
* The one remaining failure: asked which products were never ordered, the agent compares counts instead of listing the products.
* Both sets are small, and their questions state tie rules and required columns clearly. Vaguer real-world questions will likely score lower.

To run it from the repository root (finished questions are skipped, so use a new results file for a fresh run):

```bash
python evals/run_evals.py evals/holdout.json evals/my_run.csv
```

## Roadmap

**Done:** tool-calling agent, read-only database access, evaluation runner.

**Next, in order:**

1. Langfuse tracing
2. LangGraph rebuild
3. Agentic RAG
4. FastAPI multi-tenant API, where companies upload their own data
5. Qdrant hybrid search
6. MCP (Model Context Protocol) and A2A (Agent2Agent)
7. Deployment (AWS, Docker, CI/CD)
8. Query cache ([design](docs/query-cache.md))
