import csv
import json
import math
import os
import time
from decimal import Decimal

from langchain_core.messages import AIMessage
from tools.sql_tools import _get_connection,query_database
from main import llm,Conversation,model_name



def get_agent_sql(messages):
    last_sql = None 
    for m in messages:
        if isinstance(m, AIMessage):
            for call in m.tool_calls:
                if call["name"] == "query_database":
                    last_sql = call["args"]["sql_query"]
    return last_sql

def run_sql(sql_query):
    stripped = sql_query.strip().rstrip(";")
    with _get_connection() as conn:
            with conn.cursor() as cur:
                cur.execute(stripped)
                columns = [desc[0] for desc in cur.description]
                rows = cur.fetchall()
            return rows

def values_match(a, b):
    numbers = (int, float, Decimal)
    if isinstance(a, numbers) and isinstance(b, numbers):
        return math.isclose(a, b, abs_tol=0.011)  # allow a one-cent rounding gap
    return a == b

def same_result(mine,agent):
    if len(mine) != len(agent):
        return False
    for my_row, agent_row in zip(sorted(mine), sorted(agent)):
        if len(my_row) != len(agent_row):
            return False
        if not all(values_match(a, b) for a, b in zip(my_row, agent_row)):
            return False
    return True


tools = [query_database]
tool_map = {"query_database":query_database}
llm_with_tools = llm.bind_tools(tools)

with open("evals/golden.json", encoding = "utf-8") as f:
    golden = json.load(f)

RESULTS_FILE = "evals/results.csv"
FIELDS = ["id", "model", "result", "seconds", "agent_sql"]

# questions already scored with this model are skipped
done = set()
if os.path.exists(RESULTS_FILE):
    with open(RESULTS_FILE, newline="", encoding="utf-8") as f:
        done = {row["id"] for row in csv.DictReader(f) if row["model"] == model_name}

for entry in golden:
    if entry["id"] in done:
        print(entry["id"], "skipped (already evaluated)")
        continue

    start = time.time()
    conversation = Conversation(llm_with_tools, tool_map=tool_map, client_id="eval")
    conversation.ask(entry["question"])  # a 429 crashes here, so nothing is saved for it
    seconds = round(time.time() - start, 2)

    my_rows = run_sql(entry["sql"])
    agent_sql = get_agent_sql(conversation.messages)
    result = "FAIL"
    if agent_sql is not None:
        try:
            if same_result(my_rows, run_sql(agent_sql)):
                result = "PASS"
        except Exception as error:  # the agent's SQL is broken or can't be compared
            print(entry["id"], "error:", error)

    is_new_file = not os.path.exists(RESULTS_FILE)
    with open(RESULTS_FILE, "a", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=FIELDS)
        if is_new_file:
            writer.writeheader()
        writer.writerow({"id": entry["id"], "model": model_name, "result": result,
                         "seconds": seconds, "agent_sql": agent_sql})

    print(entry["id"], result, f"{seconds}s")
    time.sleep(10)  # stay under 15 requests per minute