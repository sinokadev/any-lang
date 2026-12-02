from tokens import *

def _is_number(val):
    return isinstance(val, (int, float)) and not isinstance(val, bool)


def _values_equal(left, right):
    if isinstance(left, bool) or isinstance(right, bool):
        return type(left) is type(right) and left == right
    return left == right


class ReturnException(Exception):
    def __init__(self, value):
        self.value = value

class Environment:
    def __init__(self, parent=None):
        self.variables = {}
        self.funcs = {}
        self.parent = parent
    
    def get_variable(self, name):
        if name in self.variables:
            return self.variables[name]
        elif self.parent:
            return self.parent.get_variable(name)
        else:
            raise RuntimeError(f"Undefined variable: {name}")

    def get_function(self, name):
        if name in self.funcs:
            return self.funcs[name]
        elif self.parent:
            return self.parent.get_function(name)
        else:
            raise RuntimeError(f"Undefined function: {name}")



    def eval_call(self, ast):
        func_name = ast["name"]
        args = [self.eval_expr(arg) for arg in ast["args"]]

        func_entry = self.get_function(func_name)

        if callable(func_entry):
            return func_entry(*args)

        func = func_entry["node"]
        def_env = func_entry["env"]

        if len(args) != len(func["params"]):
            raise RuntimeError(
                f"Function '{func_name}' expected {len(func['params'])} argument(s), got {len(args)}"
            )

        local_env = Environment(parent=def_env)

        for param, arg in zip(func["params"], args):
            local_env.variables[param] = arg

        try:
            for stmt in func["body"]:
                local_env.eval_line(stmt)
        except ReturnException as r:
            return r.value

        return None

    def eval_let(self, node):
        name = node["name"]
        value_ast = node["value"]["expr"]
        self.variables[name] = self.eval_expr(value_ast)

    def eval_expr(self, ast):
        t = ast["type"]

        if t == "number":
            return int(ast["value"])
        elif t == "string":
            return ast["value"]
        if t == "variable":
            if ast["value"] in KEYWORDS:
                raise RuntimeError(f"Invalid variable name '{ast['value']}': reserved keyword")
            return self.get_variable(ast["value"])

        elif t == "unary":
            op = ast["operator"]
            val = self.eval_expr(ast["operand"])
            if not _is_number(val):
                raise RuntimeError(f"Unsupported operand type for unary '{op}': {type(val).__name__}")
            if op == "+":
                return +val
            elif op == "-":
                return -val
            raise RuntimeError(f"Unknown unary operator: {op}")
        elif t == "binary":
            left = self.eval_expr(ast["left"])
            right = self.eval_expr(ast["right"])
            return self._eval_binary(ast["operator"], left, right)
        elif t == "call":
            return self.eval_call(ast)
        elif t == "bool":
            return ast["value"]
        else:
            raise RuntimeError(f"Unknown AST node type: {t}")

    def _eval_binary(self, op, left, right):
        if op == "==":
            return _values_equal(left, right)
        if op == "!=":
            return not _values_equal(left, right)

        both_num = _is_number(left) and _is_number(right)
        both_str = isinstance(left, str) and isinstance(right, str)

        if op == "+":
            if both_num or both_str:
                return left + right
        elif op in ("-", "*", "/"):
            if both_num:
                if op == "/":
                    if right == 0:
                        raise RuntimeError("Division by zero")
                    return left / right
                return left - right if op == "-" else left * right
        elif op in ("<", ">", "<=", ">="):
            if both_num or both_str:
                if op == "<":
                    return left < right
                if op == ">":
                    return left > right
                if op == "<=":
                    return left <= right
                return left >= right
        else:
            raise RuntimeError(f"Unknown binary operator: {op}")

        raise RuntimeError(
            f"Unsupported operand types for '{op}': {type(left).__name__} and {type(right).__name__}"
        )

    def eval_assign(self, node):
        name = node["target"]
        if name in self.variables:
            self.variables[name] = self.eval_expr(node["value"])
        elif self.parent:
            # 부모 환경에도 있는지 체크
            self.parent.eval_assign(node)
        else:
            raise RuntimeError(f"Cannot assign to undefined variable '{name}'")


    def eval_line(self, node):
        t = node["type"]

        if t == "let":
            self.eval_let(node)

        elif t == "call":
            self.eval_expr(node)

        elif t == "func":
            # 함수 정의와 정의 시점의 환경(렉시컬 스코프)을 저장
            self.funcs[node["name"]] = {"node": node, "env": self}
        
        elif t == "return":
            value = None
            if node["expr"] is not None:
                value = self.eval_expr(node["expr"])
            raise ReturnException(value)
        elif t == "if":
            cond = self.eval_expr(node["condition"])
            if cond:
                for stmt in node["then"]:
                    self.eval_line(stmt)
            elif node.get("else"):
                for stmt in node["else"]:
                    self.eval_line(stmt)
        elif t == "for":
            while self.eval_expr(node["condition"]):
                for stmt in node["body"]:
                    self.eval_line(stmt)
        elif t == "assign":
            self.eval_assign(node)

        else:
            # 타입이 이상하거나 변수 단독일 때도 eval_expr로 검사
            self.eval_expr(node)

    
    def eval_program(self, ast_list):
        try:
            for node in ast_list:
                self.eval_line(node)
        except ReturnException:
            raise RuntimeError("'return' outside function")