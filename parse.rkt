#lang racket

;
; configuration
;

; may be deprecated
(define line-separator "LF")

; locations of source files and html output files
(define blog-content (getenv "BLOG_CONTENT"))
(define gemtext-location (build-path blog-content "gemtext"))
(define html-location (build-path blog-content "html"))
(define html-extension ".html")
(define gmi-extension ".gmi")

; gemini prefixes
; each line's whitespaces are normalized to a single space, so any whitespaces will match
(define heading-1-prefix "# ")
(define heading-2-prefix "## ")
(define heading-3-prefix "### ")
(define list-item-prefix "* ")
(define block-quote-prefix "> ")
(define link-prefix "=> ")
(define preformatted-prefix "```")

;
; main function
;

; descends into file lines stream and builds the html equivalent of each line
(define (parse-lines post-name)
  (let ([lines (create-line-stream post-name)]
        [html-file (get-empty-html-file* post-name)])
    ; block-end-check contains a procedure to allow the list item and formatted text cases to
    ; check if their paragraph has ended before any logic executes on the next line.
    (let loop ([lines lines]
               [state "none"]) ; no-block-end-check args are ignored.
      ; descend into lines list
      (parse-single-line (car lines)
                         state
                         (lambda (new_state)
                           loop
                           lines
                           new_state)
                         html-file))))

;
; main parser logic
;

; call line editor based on line type
; state can be "preformatted", "list", or "none".  The program should throw an error any other state.
(define (parse-single-line line state loop html-file)
  ; may have to shim string-normalize-spaces if it doesn't work
  (let* ([normalized-line (string-normalize-spaces line)]
         ; #f if this is not the end of a block. </ul> or ... if this is the end of a block
         ; TODO change the ... to the actual formatted text html closer
         [block-end-check-return (block-end-check state normalized-line)])
    (cond
      ; heading 1
      [(string-prefix? normalized-line heading-1-prefix)
       (write-html-line (add-html-bookends normalized-line "<h1>" "</h1>") html-file)
       (loop "none")]

      ; heading 2
      [(string-prefix? normalized-line heading-2-prefix)
       (write-html-line (add-html-bookends normalized-line "<h2>" "</h2>") html-file)
       (loop "none")]

      ; heading 3
      [(string-prefix? normalized-line heading-3-prefix)
       (write-html-line (add-html-bookends normalized-line "<h3>" "</h3>") html-file)
       (loop "none")]

      ; list item
      [(string-prefix? normalized-line list-item-prefix)
       (cond
         ; if beginning of a list: prepend list item with <ul>
         [(string=? state "none")
          (write-html-line "<ul>" html-file)
          (write-html-line (add-html-bookends normalized-line "<li>" "</li>") html-file)
          (loop "list")]
         ; if in a list
         [(string=? state "list")
          (write-html-line (add-html-bookends normalized-line "<li>" "</li>") html-file)
          (loop "list")]
         ; else throw an error
         [else (raise-user-error (string append "invalid state: " state))])]

      ; block quote
      [(string-prefix? normalized-line block-quote-prefix)
       (write-html-line (add-html-bookends normalized-line "<blockquote>" "</blockquote>") html-file)
       (loop "none")]

      ; link
      [(string-prefix? normalized-line link-prefix)
       (let ([line-list (string-split normalized-line)])
         (write-html-line (add-html-bookends
                           (string-append
                            "<a href=\"" (cdar line-list) "\">"
                            (string-join (cddr line-list))
                            "</a>"))
                          html-file))
       (loop "none")]

      ; preformatted text
      [(string-prefix? normalized-line preformatted-prefix)
       (cond
         ; if beginning of preformatted text: prepend item with <pre><code>
         [(and (string=? state "none")) (write-html-line "<pre><code>" html-file)])]
      
      [else
       (begin
         (write-html-line
          (format-normal-text normalized-line)
          html-file)
         (loop "none"))])))

;
; state checkers
;

(define (block-end-check state normalized-line)
  (cond
    [(string=? state "list") (check-if-list-end normalized-line)]
    [(string=? state "preformatted") (check-if-preformatted-end normalized-line)]
    [(string=? state "none") (no-block-end-check #f)]
    [else (raise-user-error "invalid state")]))

; placeholder that returns #f if no check is required at the end of the line
(define no-block-end-check (lambda (_) #f))

; check if next line is another list element or if the list should be closed
; if true, returns the required html list end symbol
(define (check-if-list-end normalized-line)
  (if (string-prefix? normalized-line list-item-prefix) "" "</ul>"))

; check if the next line is the end of formatted text or if the parser should return to base state
; if true, returns the html formatted text end symbol
(define (check-if-preformatted-end normalized-line)
  (if (string-prefix? normalized-line preformatted-prefix)
      "</ul>" ; TODO change this to the actual html
      ""))

;
; string operations helpers
;

; test if paragraph delimeters are required for lists and formatted text blocks
(define (add-para-delims line test-procedure state-flag opening closing)
  (cond

    ; apply test procedure and add paragraph delimiters as necessary to line.
    ; adds html bookends to line before returning
    [(string=? "beginning" (test-procedure state-flag line)) (string-append)]))

; format html blocks
(define (add-html-bookends line opening-tag closing-tag)
  (let ([line-list (string-split line)])
    (string-append opening-tag (string-append (string-join (cdr line-list)) closing-tag))))

; format normal text block
(define (format-normal-text normalized-line) normalized-line)

; may be deprecated
(define (linesep-mode line-separator)
  (cond
    [(equal? line-separator "LF") 'linefeed]
    [(equal? line-separator "CR") 'return]
    [(equal? line-separator "CRLF") 'return-linefeed]
    [else 'any]))

;
; file io
;

(define (create-line-stream filename)
  (string-split
   (with-input-from-file
       (build-post-path gemtext-location filename gmi-extension)
     (lambda () (port->string)))
   "\n")) ; TODO: make this sensitive to system newline settings

(define (build-post-path base-path post-name file-extension)
  (build-path base-path (string-append post-name file-extension)))

(define (get-empty-html-file* post-name)
  (let ([html-path (build-post-path html-location post-name html-extension)])
    (cond [(file-exists? html-path)
           (display (string-append (path->string html-path) " exists.  Replace it? (yes/no): "))
           (let ([user-choice (read-line (current-input-port) 'any)])
             (if (string=? user-choice "yes")
                 (begin
                   (delete-file html-path)
                   (values html-path))
                 (begin
                   (display "exiting")
                   (exit))))]
           [(values html-path)])))

; one level of indirection, however it will hold any logic that needs processing on all writes
(define (write-html-line line filename)
  (with-output-to-file filename (lambda () (writeln line))))
