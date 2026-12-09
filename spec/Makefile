# The second run reads the bibliography and the table of contents, the third one the numbers of the
# entries of the bibliography, and the index, which makeindex makes from the pages of the second run.
all: metagen
	pdflatex lama-spec.tex
	bibtex lama-spec
	pdflatex lama-spec.tex
	makeindex lama-spec
	pdflatex lama-spec.tex

metagen:
	git rev-parse --verify HEAD | LC_TIME=en_US.UTF-8 git show --no-patch --no-notes --pretty='%cd' --date=format:"%B, %e, %Y" > commitdate.tex

# The HTML version, made with LaTeXML (https://math.nist.gov/~BMiller/LaTeXML/, the "latexml"
# package of Debian and Ubuntu): "make html" makes $(HTML_DIR)/index.html, "make site" puts the PDF
# next to it, as on https://pltools.github.io/Lama/.  html/lama-html.ltxml adapts the conversion,
# html/lama-html.css styles the page; the intermediate XML and the logs are in $(XML_DIR).
LATEXML     ?= latexml
LATEXMLPOST ?= latexmlpost
HTML_DIR    ?= _html
XML_DIR     ?= _latexml

# --nocomments: the comments of the sources, and the line numbers which latexml adds as comments every
# 25 lines, are not in the page, but as comments in the XML they change it where they fall: one
# between a formula and the caption of a figure adds a line break.
html: metagen
	mkdir -p $(XML_DIR)
	$(LATEXML) --quiet --nocomments --path=html --preload=lama-html.ltxml \
	  --log=$(XML_DIR)/latexml.log --dest=$(XML_DIR)/lama-spec.xml lama-spec.tex
	rm -rf $(HTML_DIR)
# --novalidate: latexml has validated the document; latexmlpost adds the CSS of --css as an
# ltx:resource at its end, where the schema does not allow it.
	$(LATEXMLPOST) --quiet --novalidate --format=html5 --nosplit --splitnaming=label \
	  --navigationtoc=context --css=$(CURDIR)/html/lama-html.css \
	  --log=$(XML_DIR)/latexmlpost.log --dest=$(HTML_DIR)/index.html $(XML_DIR)/lama-spec.xml
	rm -f $(HTML_DIR)/LaTeXML.cache
# Browsers ignore the lspace of an invisible operator which is the only operator of a row of texts
# (a MathML "embellished operator", as in "else" \s \nonterm{scopeExpression} of a grammar), an
# mspace of the same width they do not.  The target of the links to a non-terminal, "nt-x", is in
# a grammar, a formula, and latexmlpost appends "nest" to the ids of its MathML.
	perl -CSD -pi -e 's{<mo lspace="([^"]*)">\x{2062}</mo>}{<mspace width="$$1"/>}g;' \
	  -e 's{ (name|id)="(nt-[^"]*)nest"}{ $$1="$$2"}g' $(HTML_DIR)/index.html
# The example programs, with their inputs and expected outputs (see examples/gen.ml): the attribute
# data-lama-example of a listing of \lamaexample is the path of its program, examples/<name>.lama.
	mkdir -p $(HTML_DIR)/examples
	cp examples/*.lama examples/*.input examples/*.expected $(HTML_DIR)/examples/
	@tail -n 1 $(XML_DIR)/latexml.log $(XML_DIR)/latexmlpost.log

site: all html
	cp lama-spec.pdf $(HTML_DIR)/

clean:
	rm -Rf *~ *.log *.aux *.toc *.bbl *.blg *.out *.idx *.ind *.ilg *.bak *.pdf $(HTML_DIR) $(XML_DIR)

.PHONY: all metagen html site clean
