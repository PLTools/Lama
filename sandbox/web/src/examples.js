// The examples of the page: ../../examples/NAME.lama, with its input NAME.input if it has one
import factorial from "../../examples/factorial.lama";
import factorialInput from "../../examples/factorial.input";
import lists from "../../examples/lists.lama";
import trees from "../../examples/trees.lama";
import treesInput from "../../examples/trees.input";
import closures from "../../examples/closures.lama";
import operators from "../../examples/operators.lama";
import failure from "../../examples/failure.lama";

export const examples = [
  { name: "factorial", title: "Factorials (reads input)", source: factorial, input: factorialInput },
  { name: "lists", title: "Lists and higher-order functions", source: lists, input: "" },
  { name: "trees", title: "Binary search trees (reads input)", source: trees, input: treesInput },
  { name: "closures", title: "Closures", source: closures, input: "" },
  { name: "operators", title: "Infix operators", source: operators, input: "" },
  { name: "failure", title: "A failure at run time", source: failure, input: "" },
];
