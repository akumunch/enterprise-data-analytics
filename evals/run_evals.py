from langchain_core.messages import AIMessage
from tools.sql_tools import _get_connection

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
def same_result(mine,agent):
    return sorted(mine)==sorted(agent)

agent_sql = get_agent_sql()