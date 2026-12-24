#lang racket
(require xml)

;
; configuration
;

; may be deprecated
(define line-separator "LF")

; locations of source files and html output files
(define blog-content (getenv "BLOG_CONTENT"))
(define gemtext-location (build-path blog-content "gemtext"))
(define dist (getenv "BLOG_DIST_PATH"))
(define html-location (build-path dist "html"))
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

; states
(define preformatted-state "preformatted")
(define list-state "list")
(define no-state "none")

; more descriptive form of "" for no data
(define no-data "")

;
; main function
;

; descends into file lines stream and builds the html equivalent of each line
(define (parse-lines post-name)
  (letrec ([lines (create-line-stream post-name)]
           [html-file (get-empty-html-file* post-name)]
           [loop (lambda (lines state html-file data)
                   (if (pair? lines)
                       (parse-single-line* (car lines)
                                          state
                                          (lambda (new-state data)
                                            (loop (cdr lines) new-state html-file data))
                                          html-file
                                          data)
                       (values 0)))])
    (loop lines "none" html-file no-data)))

;
; main parser logic
;

(define (parse-single-line* line state loop html-file data)

  ; write list items if at the end of a list before parsing line
  (when (and (string=? state "list")
             (not (string-prefix? line list-item-prefix)))
    (write-html* `,data html-file))
  
  (cond
    ; beginning of a preformatted block
    [(and (string=? state no-state)
          (string-prefix? line preformatted-prefix))
     (loop preformatted-state no-data)]

    ; middle of a preformatted block
    [(and (string=? state preformatted-state)
          (string-prefix? line preformatted-prefix))
     (loop preformatted-state (string-join (cons data line) (newline)))]
    
    ; end of a preformatted block
    [(and (string=? state preformatted-state)
          (string-prefix? line preformatted-prefix)) ; end of a preformatted block
     (write-html* `(pre (code ,data)) html-file) ; there should be nothing after the closing "```"
     (loop no-state no-data)]
    
    ; heading 1
    [(string-prefix? line heading-1-prefix)
     (write-html* `(h1 ,(without-prefix line)) html-file)
     (loop no-state no-data)]

    ; heading 2
    [(string-prefix? line heading-2-prefix)
     (write-html* `(h2 ,(without-prefix line)) html-file)
     (loop no-state no-data)]

    ; heading 3
    [(string-prefix? line heading-3-prefix)
     (write-html* `(h3 ,(without-prefix line)) html-file)
     (loop no-state no-data)]

    ; initial list item
    [(and (string-prefix? line list-item-prefix)
          (string=? state no-state))
     (loop list-state `(ul (li ,(without-prefix line))))]

    ; follow-on list item
    [(string-prefix? line list-item-prefix)
     (loop list-state (append data (list `(li ,(without-prefix line)))))]

    ; block quote
    [(string-prefix? line block-quote-prefix)
     (write-html* `(blockquote ,(without-prefix line)) html-file)
     (loop no-state no-data)]

    ; link
    [(string-prefix? line link-prefix)
     (let ([line-list (string-split line)])
       (write-html*
        `(a ([href ,(cadr line-list)])
            ,(string-join (cddr line-list)))
        html-file)
       (loop no-state no-data))]
    
    [else
     (write-html* line html-file)
     (loop no-state no-data)]))

;
; string operations helpers
;

; format html blocks
(define (add-html-bookends line opening-tag closing-tag)
  (string-append opening-tag line closing-tag))

; format normal text block
(define (format-normal-text normalized-line)
  (if (non-empty-string? normalized-line)
      (string-append "<p>" normalized-line "</p>")
      normalized-line))

(define (without-prefix line)
  (string-join (cdr (string-split line))))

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
           (begin
             (delete-file html-path)
             (values html-path))]
          [(values html-path)])))

; one level of indirection, however it will hold any logic that needs processing on all writes
(define (write-html* line filename)
  (with-output-to-file filename
    (lambda () (display-xml/content (xexpr->xml line) #:indentation 'scan))
    #:exists 'append))
