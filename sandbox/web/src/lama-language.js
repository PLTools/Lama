// The Lama language for Monaco: a Monarch tokenizer written from the lexer of the compiler
// (Language.run_parser in src/Language.ml and the lexers of Ostap it uses), and the brackets and
// comments of the language.
//
// The lexer of the compiler:
// - skips blanks (space, tab, newline, carriage return), "--" comments to the end of the line and
//   nested "(* ... *)" comments before every token;
// - keywords: those of run_parser below;
// - identifiers: [a-z][a-zA-Z_0-9']* (not a keyword) and [A-Z][a-zA-Z_0-9']* (constructors and
//   units);
// - decimal constants: -?[0-9]+ (the sign is taken as the operator "-" here);
// - strings: "..." with "" for a double quote; \n, \t and \r stand for control characters, a
//   backslash before any other character is kept;
// - characters: 'c' (any character but a quote), '' for a quote, '\n' and '\t';
// - infix operators: [+*/%$#@!|&^~?<>:=\-]+.

export const id = "lama";

export const keywords = [
  "skip",
  "if", "then", "else", "elif", "fi",
  "let", "in",
  "while", "do", "od",
  "for",
  "fun", "var", "public", "external", "import",
  "case", "of", "esac",
  "box", "val", "str", "sexp", "array",
  "infix", "infixl", "infixr", "at", "before", "after",
  "true", "false", "lazy", "eta", "syntax",
];

export const tokenizer = {
  defaultToken: "invalid",
  keywords,
  brackets: [
    { open: "{", close: "}", token: "delimiter.curly" },
    { open: "[", close: "]", token: "delimiter.square" },
    { open: "(", close: ")", token: "delimiter.parenthesis" },
  ],
  tokenizer: {
    root: [
      { include: "@blanks" },
      [/[a-z][a-zA-Z_0-9']*/, { cases: { "@keywords": "keyword", "@default": "identifier" } }],
      [/[A-Z][a-zA-Z_0-9']*/, "type.identifier"],
      [/_/, "keyword"],
      [/[0-9]+/, "number"],
      [/"/, "string", "@string"],
      [/'(?:\\[nt]|''|[^'])'/, "string.char"],
      [/[+*/%$#@!|&^~?<>:=-]+/, "operator"],
      [/[{}()[\]]/, "@brackets"],
      [/[,;.]/, "delimiter"],
    ],
    // before every token, as the lexer skips them
    blanks: [
      [/[ \t\r\n]+/, ""],
      [/--.*$/, "comment"],
      [/\(\*/, "comment", "@comment"],
    ],
    comment: [
      [/[^(*]+/, "comment"],
      [/\(\*/, "comment", "@push"],
      [/\*\)/, "comment", "@pop"],
      [/[(*]/, "comment"],
    ],
    string: [
      [/[^"\\]+/, "string"],
      [/\\[ntr]/, "string.escape"],
      [/\\/, "string"],
      [/""/, "string.escape"],
      [/"/, "string", "@pop"],
    ],
  },
};

export const configuration = {
  comments: { lineComment: "--", blockComment: ["(*", "*)"] },
  brackets: [
    ["{", "}"],
    ["[", "]"],
    ["(", ")"],
  ],
  autoClosingPairs: [
    { open: "{", close: "}" },
    { open: "[", close: "]" },
    { open: "(", close: ")" },
    { open: '"', close: '"', notIn: ["string", "comment"] },
  ],
  surroundingPairs: [
    { open: "{", close: "}" },
    { open: "[", close: "]" },
    { open: "(", close: ")" },
    { open: '"', close: '"' },
  ],
  // a word is an identifier (with its quotes) or a number
  wordPattern: /[a-zA-Z][a-zA-Z_0-9']*|[0-9]+/,
  indentationRules: {
    increaseIndentPattern: /(\b(then|else|do|of)\b|[{(\[]|->)\s*$/,
    decreaseIndentPattern: /^\s*(\b(fi|od|esac|elif|else)\b|[})\]])/,
  },
};

// Colours of the tokens, on a white background as on the page of the specification (lama-html.css)
export const theme = {
  base: "vs",
  inherit: true,
  rules: [
    { token: "keyword", foreground: "6d3fa0", fontStyle: "bold" },
    { token: "comment", foreground: "5f6368", fontStyle: "italic" },
    { token: "string", foreground: "0b6e4f" },
    { token: "string.char", foreground: "0b6e4f" },
    { token: "string.escape", foreground: "8a4b08" },
    { token: "number", foreground: "0451a5" },
    { token: "operator", foreground: "333333" },
    { token: "type.identifier", foreground: "8a3324" },
    { token: "invalid", foreground: "c00000" },
  ],
  colors: {},
};

export function register(monaco) {
  monaco.languages.register({ id, extensions: [".lama"], aliases: ["Lama", "lama"] });
  monaco.languages.setMonarchTokensProvider(id, tokenizer);
  monaco.languages.setLanguageConfiguration(id, configuration);
  monaco.editor.defineTheme(id, theme);
}
