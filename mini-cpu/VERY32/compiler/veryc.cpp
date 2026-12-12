// VERY-RISC-32 mini-C compiler
// Supported subset: one main() function, int scalars, assignments, arithmetic
// (+, -, *, /), if/else, while, comparisons, and return.
// Output: big-endian boot image: uint32 word count followed by 32-bit words.

#include <algorithm>
#include <cctype>
#include <cstdint>
#include <cstdlib>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <limits>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

namespace veryc {

struct CompileError : std::runtime_error {
    using std::runtime_error::runtime_error;
};

struct Token {
    std::string text;
    unsigned line = 1;
    unsigned column = 1;
};

class Lexer {
public:
    explicit Lexer(std::string source) : source_(std::move(source)) {}

    std::vector<Token> run() {
        std::vector<Token> out;
        while (pos_ < source_.size()) {
            const char c = source_[pos_];
            if (c == ' ' || c == '\t' || c == '\r' || c == '\n') {
                advance();
                continue;
            }
            if (c == '/' && peek(1) == '/') {
                while (pos_ < source_.size() && source_[pos_] != '\n') advance();
                continue;
            }
            if (c == '/' && peek(1) == '*') {
                const unsigned start_line = line_;
                const unsigned start_col = column_;
                advance(); advance();
                bool closed = false;
                while (pos_ < source_.size()) {
                    if (source_[pos_] == '*' && peek(1) == '/') {
                        advance(); advance();
                        closed = true;
                        break;
                    }
                    advance();
                }
                if (!closed) fail("unterminated block comment", start_line, start_col);
                continue;
            }

            const unsigned token_line = line_;
            const unsigned token_col = column_;
            if (is_ident_start(c)) {
                std::string text;
                while (pos_ < source_.size() && is_ident_continue(source_[pos_])) {
                    text.push_back(source_[pos_]);
                    advance();
                }
                out.push_back({text, token_line, token_col});
                continue;
            }
            if (c >= '0' && c <= '9') {
                std::string text;
                if (c == '0' && (peek(1) == 'x' || peek(1) == 'X')) {
                    text.push_back(source_[pos_]); advance();
                    text.push_back(source_[pos_]); advance();
                    const std::size_t digits_start = text.size();
                    while (pos_ < source_.size() && is_hex(source_[pos_])) {
                        text.push_back(source_[pos_]); advance();
                    }
                    if (text.size() == digits_start)
                        fail("hexadecimal literal has no digits", token_line, token_col);
                } else {
                    while (pos_ < source_.size() && source_[pos_] >= '0' && source_[pos_] <= '9') {
                        text.push_back(source_[pos_]); advance();
                    }
                }
                out.push_back({text, token_line, token_col});
                continue;
            }

            std::string op(1, c);
            const std::string two = op + peek(1);
            if (two == "==" || two == "!=" || two == "<=" || two == ">=") {
                op = two;
                advance(); advance();
            } else if (std::string("{}();,+-*/=!<>").find(c) != std::string::npos) {
                advance();
            } else {
                fail(std::string("unexpected character '") + c + "'", token_line, token_col);
            }
            out.push_back({op, token_line, token_col});
        }
        out.push_back({"<eof>", line_, column_});
        return out;
    }

private:
    std::string source_;
    std::size_t pos_ = 0;
    unsigned line_ = 1;
    unsigned column_ = 1;

    char peek(std::size_t ahead) const {
        const std::size_t p = pos_ + ahead;
        return p < source_.size() ? source_[p] : '\0';
    }
    void advance() {
        if (source_[pos_] == '\n') { ++line_; column_ = 1; }
        else { ++column_; }
        ++pos_;
    }
    static bool is_ident_start(char c) {
        return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_';
    }
    static bool is_ident_continue(char c) {
        return is_ident_start(c) || (c >= '0' && c <= '9');
    }
    static bool is_hex(char c) {
        return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F');
    }
    [[noreturn]] static void fail(const std::string &message, unsigned line, unsigned col) {
        std::ostringstream s;
        s << "line " << line << ", column " << col << ": " << message;
        throw CompileError(s.str());
    }
};

// 32-bit fixed-width instruction encoding.
enum Opcode : uint32_t {
    OP_NOP  = 0x00,
    OP_ADD  = 0x01,
    OP_SUB  = 0x02,
    OP_MUL  = 0x03,
    OP_DIV  = 0x04,
    OP_AND  = 0x05,
    OP_OR   = 0x06,
    OP_XOR  = 0x07,
    OP_NOR  = 0x08,
    OP_NOT  = 0x09,
    OP_MOV  = 0x0A,
    OP_ADDI = 0x0B,
    OP_LUI  = 0x0C,
    OP_ORI  = 0x0D,
    OP_LD   = 0x10,
    OP_ST   = 0x11,
    OP_BEQ  = 0x12,
    OP_BNE  = 0x13,
    OP_BLT  = 0x14,
    OP_BGE  = 0x15,
    OP_JMP  = 0x16,
    OP_HALT = 0x3F
};

static uint32_t encode_r(Opcode op, unsigned rd, unsigned rs1, unsigned rs2) {
    return (static_cast<uint32_t>(op) << 26) | (rd << 22) | (rs1 << 18) | (rs2 << 14);
}
static uint32_t encode_i(Opcode op, unsigned rd, unsigned rs1, uint32_t imm18) {
    return (static_cast<uint32_t>(op) << 26) | (rd << 22) | (rs1 << 18) | (imm18 & 0x3FFFFu);
}
static uint32_t encode_jmp(uint32_t target) {
    if (target >= (1u << 26)) throw CompileError("jump target exceeds the 26-bit address field");
    return (static_cast<uint32_t>(OP_JMP) << 26) | target;
}

class Compiler {
public:
    explicit Compiler(std::vector<Token> tokens) : tokens_(std::move(tokens)) {
        // r0 is hardwired to zero; r1-r8 hold source variables; r9-r14 are temporaries;
        // r15 is the return-value register exposed by the CPU top level.
        for (unsigned r = 9; r <= 14; ++r) temp_free_.push_back(r);
    }

    std::vector<uint32_t> compile() {
        parse_function();
        // An implicit HALT is required for control-flow paths that fall through
        // even when another branch contains an explicit return.
        emit(static_cast<uint32_t>(OP_HALT) << 26);
        if (code_.size() > (1u << 26)) throw CompileError("program is too large for the 26-bit jump address space");
        return code_;
    }

private:
    struct Value { unsigned reg; bool temporary; };
    struct Condition { std::string op; unsigned lhs; unsigned rhs; };

    std::vector<Token> tokens_;
    std::size_t pos_ = 0;
    std::vector<uint32_t> code_;
    std::unordered_map<std::string, unsigned> variables_;
    std::vector<unsigned> temp_free_;
    bool returned_ = false;

    const Token &tok() const { return tokens_.at(pos_); }
    const Token &look(std::size_t n = 1) const { return tokens_.at(std::min(pos_ + n, tokens_.size() - 1)); }
    bool at(const std::string &s) const { return tok().text == s; }
    bool accept(const std::string &s) { if (at(s)) { ++pos_; return true; } return false; }
    Token take() { Token t = tok(); ++pos_; return t; }
    Token expect(const std::string &s) {
        if (!at(s)) error("expected '" + s + "', got '" + tok().text + "'");
        return take();
    }
    [[noreturn]] void error(const std::string &message) const {
        std::ostringstream s;
        s << "line " << tok().line << ", column " << tok().column << ": " << message;
        throw CompileError(s.str());
    }
    unsigned emit(uint32_t word) { code_.push_back(word); return static_cast<unsigned>(code_.size() - 1); }

    unsigned alloc_temp() {
        if (temp_free_.empty()) error("expression is too deeply nested (more than six live temporaries)");
        unsigned r = temp_free_.back();
        temp_free_.pop_back();
        return r;
    }
    void release(Value v) { if (v.temporary) temp_free_.push_back(v.reg); }
    unsigned variable(const std::string &name) {
        auto it = variables_.find(name);
        if (it == variables_.end()) error("use of undeclared variable '" + name + "'");
        return it->second;
    }
    unsigned declare(const std::string &name) {
        if (variables_.count(name)) error("redeclaration of variable '" + name + "' (shadowing is not supported)");
        if (variables_.size() >= 8) error("the current compiler backend supports at most eight scalar variables");
        const unsigned r = static_cast<unsigned>(variables_.size() + 1);
        variables_.emplace(name, r);
        return r;
    }

    void parse_function() {
        // Accept int main(), int main(void), or void main().
        if (accept("int")) {
        } else if (accept("void")) {
        } else {
            error("expected 'int main()' or 'void main()'");
        }
        expect("main");
        expect("(");
        if (accept("void")) { /* empty parameter list */ }
        else if (!at(")")) error("main() does not accept parameters in this mini-C subset");
        expect(")");
        parse_block();
        expect("<eof>");
    }

    void parse_block() {
        expect("{");
        while (!at("}") && !at("<eof>")) parse_statement();
        expect("}");
    }

    void parse_statement() {
        if (at("{")) { parse_block(); return; }
        if (accept(";")) return;
        if (accept("int")) { parse_declaration(); return; }
        if (accept("if")) { parse_if(); return; }
        if (accept("while")) { parse_while(); return; }
        if (accept("return")) { parse_return(); return; }
        if (tok().text.size() && (std::isalpha(static_cast<unsigned char>(tok().text[0])) || tok().text[0] == '_')) {
            parse_assignment();
            return;
        }
        error("expected a declaration, assignment, if, while, return, or block");
    }

    void parse_declaration() {
        do {
            Token name = take();
            if (name.text.empty() || !(std::isalpha(static_cast<unsigned char>(name.text[0])) || name.text[0] == '_'))
                error("expected a variable name after 'int'");
            const unsigned dst = declare(name.text);
            if (accept("=")) {
                Value rhs = parse_expression();
                emit(encode_r(OP_MOV, dst, rhs.reg, 0));
                release(rhs);
            }
        } while (accept(","));
        expect(";");
    }

    void parse_assignment() {
        const std::string name = take().text;
        const unsigned dst = variable(name);
        expect("=");
        Value rhs = parse_expression();
        emit(encode_r(OP_MOV, dst, rhs.reg, 0));
        release(rhs);
        expect(";");
    }

    void parse_return() {
        Value value = parse_expression();
        emit(encode_r(OP_MOV, 15, value.reg, 0));
        release(value);
        expect(";");
        emit(static_cast<uint32_t>(OP_HALT) << 26);
        returned_ = true;
    }

    Condition parse_condition() {
        Value lhs = parse_expression();
        std::string cmp;
        if (at("==") || at("!=") || at("<") || at("<=") || at(">") || at(">=")) cmp = take().text;
        else cmp = "!="; // C truthiness: expression != 0.
        Value rhs{0, false};
        if (!at(")")) rhs = parse_expression();
        Condition c{cmp, lhs.reg, rhs.reg};
        release(lhs);
        release(rhs);
        return c;
    }

    Opcode false_branch(const std::string &cmp) const {
        if (cmp == "==") return OP_BNE;
        if (cmp == "!=") return OP_BEQ;
        if (cmp == "<")  return OP_BGE;
        if (cmp == ">=") return OP_BLT;
        if (cmp == ">")  return OP_BGE; // swapped operands below
        if (cmp == "<=") return OP_BLT; // swapped operands below
        throw CompileError("internal error: unsupported comparison '" + cmp + "'");
    }

    unsigned emit_false_branch(const Condition &c) {
        unsigned lhs = c.lhs, rhs = c.rhs;
        if (c.op == ">" || c.op == "<=") std::swap(lhs, rhs);
        const Opcode op = false_branch(c.op);
        return emit(encode_i(op, lhs, rhs, 0));
    }
    void patch_branch(unsigned at_index, unsigned target) {
        const int64_t offset = static_cast<int64_t>(target) - static_cast<int64_t>(at_index + 1);
        if (offset < -(1 << 17) || offset >= (1 << 17)) throw CompileError("conditional branch target is out of 18-bit range");
        code_.at(at_index) = (code_.at(at_index) & 0xFFFC0000u) | (static_cast<uint32_t>(offset) & 0x3FFFFu);
    }
    unsigned emit_jump_placeholder() { return emit(encode_jmp(0)); }
    void patch_jump(unsigned at_index, unsigned target) {
        code_.at(at_index) = encode_jmp(target);
    }

    void parse_if() {
        expect("(");
        Condition condition = parse_condition();
        expect(")");
        const unsigned branch_false = emit_false_branch(condition);
        parse_statement();
        if (accept("else")) {
            const unsigned jump_end = emit_jump_placeholder();
            patch_branch(branch_false, static_cast<unsigned>(code_.size()));
            parse_statement();
            patch_jump(jump_end, static_cast<unsigned>(code_.size()));
        } else {
            patch_branch(branch_false, static_cast<unsigned>(code_.size()));
        }
    }

    void parse_while() {
        const unsigned loop_start = static_cast<unsigned>(code_.size());
        expect("(");
        Condition condition = parse_condition();
        expect(")");
        const unsigned branch_false = emit_false_branch(condition);
        parse_statement();
        const unsigned jump_back = emit_jump_placeholder();
        patch_jump(jump_back, loop_start);
        patch_branch(branch_false, static_cast<unsigned>(code_.size()));
    }

    uint32_t parse_integer(const Token &t) const {
        try {
            std::size_t consumed = 0;
            const int base = (t.text.size() > 2 && t.text[0] == '0' &&
                              (t.text[1] == 'x' || t.text[1] == 'X')) ? 16 : 10;
            unsigned long long value = std::stoull(t.text, &consumed, base);
            if (consumed != t.text.size() || value > std::numeric_limits<uint32_t>::max())
                throw std::out_of_range("32-bit literal");
            return static_cast<uint32_t>(value);
        } catch (...) {
            std::ostringstream s;
            s << "line " << t.line << ", column " << t.column << ": integer literal is outside the 32-bit range: " << t.text;
            throw CompileError(s.str());
        }
    }

    Value load_constant(uint32_t value) {
        const unsigned dst = alloc_temp();
        const uint32_t high14 = (value >> 18) & 0x3FFFu;
        const uint32_t low18 = value & 0x3FFFFu;
        emit(encode_i(OP_LUI, dst, 0, high14));
        if (low18 != 0) emit(encode_i(OP_ORI, dst, dst, low18));
        return {dst, true};
    }

    Value parse_expression() { return parse_additive(); }

    Value parse_additive() {
        Value lhs = parse_multiplicative();
        while (at("+") || at("-")) {
            const std::string op = take().text;
            Value rhs = parse_multiplicative();
            unsigned dst = lhs.temporary ? lhs.reg : alloc_temp();
            emit(encode_r(op == "+" ? OP_ADD : OP_SUB, dst, lhs.reg, rhs.reg));
            if (lhs.temporary && lhs.reg != dst) release(lhs);
            release(rhs);
            lhs = {dst, true};
        }
        return lhs;
    }

    Value parse_multiplicative() {
        Value lhs = parse_unary();
        while (at("*") || at("/")) {
            const std::string op = take().text;
            Value rhs = parse_unary();
            unsigned dst = lhs.temporary ? lhs.reg : alloc_temp();
            emit(encode_r(op == "*" ? OP_MUL : OP_DIV, dst, lhs.reg, rhs.reg));
            release(rhs);
            lhs = {dst, true};
        }
        return lhs;
    }

    Value parse_unary() {
        if (accept("+")) return parse_unary();
        if (accept("-")) {
            Value operand = parse_unary();
            unsigned dst = operand.temporary ? operand.reg : alloc_temp();
            emit(encode_r(OP_SUB, dst, 0, operand.reg));
            return {dst, true};
        }
        if (accept("!")) error("logical negation is not part of this mini-C subset; use an explicit comparison");
        return parse_primary();
    }

    Value parse_primary() {
        if (accept("(")) {
            Value value = parse_expression();
            expect(")");
            return value;
        }
        if (!tok().text.empty() && tok().text[0] >= '0' && tok().text[0] <= '9') {
            Token number = take();
            return load_constant(parse_integer(number));
        }
        if (!tok().text.empty() && (std::isalpha(static_cast<unsigned char>(tok().text[0])) || tok().text[0] == '_')) {
            const unsigned r = variable(take().text);
            return {r, false};
        }
        error("expected an integer literal, variable, or parenthesized expression");
    }
};

static void write_be32(std::ostream &out, uint32_t v) {
    out.put(static_cast<char>((v >> 24) & 0xFF));
    out.put(static_cast<char>((v >> 16) & 0xFF));
    out.put(static_cast<char>((v >> 8) & 0xFF));
    out.put(static_cast<char>(v & 0xFF));
}

} // namespace veryc

int main(int argc, char **argv) {
    try {
        std::string input_path;
        std::string output_path;
        std::string hex_path;
        for (int i = 1; i < argc; ++i) {
            const std::string arg = argv[i];
            if (arg == "-o" && i + 1 < argc) output_path = argv[++i];
            else if (arg == "--hex" && i + 1 < argc) hex_path = argv[++i];
            else if (arg == "-h" || arg == "--help") {
                std::cout << "Usage: veryc <source.c> [-o image.bin] [--hex program.hex]\n"
                             "The binary image contains a 32-bit big-endian word count followed by 32-bit big-endian instructions.\n";
                return 0;
            } else if (!arg.empty() && arg[0] == '-') {
                throw veryc::CompileError("unknown option: " + arg);
            } else if (input_path.empty()) input_path = arg;
            else throw veryc::CompileError("only one input source file is supported");
        }
        if (input_path.empty()) throw veryc::CompileError("missing input source file (try --help)");
        if (output_path.empty()) {
            output_path = input_path;
            const std::size_t dot = output_path.find_last_of('.');
            if (dot != std::string::npos) output_path.resize(dot);
            output_path += ".bin";
        }

        std::ifstream input(input_path);
        if (!input) throw veryc::CompileError("cannot open input file: " + input_path);
        std::ostringstream source;
        source << input.rdbuf();
        auto tokens = veryc::Lexer(source.str()).run();
        const auto words = veryc::Compiler(std::move(tokens)).compile();

        std::ofstream binary(output_path, std::ios::binary);
        if (!binary) throw veryc::CompileError("cannot open output file: " + output_path);
        veryc::write_be32(binary, static_cast<uint32_t>(words.size()));
        for (uint32_t word : words) veryc::write_be32(binary, word);
        if (!binary) throw veryc::CompileError("failed while writing output image: " + output_path);

        if (!hex_path.empty()) {
            std::ofstream hex(hex_path);
            if (!hex) throw veryc::CompileError("cannot open hex output file: " + hex_path);
            hex << std::uppercase << std::hex << std::setfill('0');
            for (uint32_t word : words) hex << std::setw(8) << word << '\n';
            if (!hex) throw veryc::CompileError("failed while writing hex output file: " + hex_path);
        }

        std::cerr << "VERY-RISC-32: compiled " << words.size() << " instructions -> " << output_path << '\n';
        return 0;
    } catch (const std::exception &e) {
        std::cerr << "veryc: error: " << e.what() << '\n';
        return 1;
    }
}
