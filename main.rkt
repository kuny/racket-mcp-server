#lang racket

;; Minimal MCP server over stdio.
;; Protocol messages: one JSON-RPC object per line on stdin/stdout.
;; Keep stdout exclusively for protocol traffic; send diagnostics to stderr.

(require json
         racket/match)

(define server-name "kame-mapper-racket-mcp")
(define server-version "0.1.0")

;; Keep this list aligned with the protocol revisions your client supports.
(define supported-protocol-versions
  '("2025-11-25" "2025-06-18" "2025-03-26"))

(define tool-definitions
  (list
   (hasheq 'name "kame_command"
           'description "Run a small, explicitly supported kame-mapper command."
           'inputSchema
           (hasheq 'type "object"
                   'properties
                   (hasheq 'command
                           (hasheq 'type "string"
                                   'description "Command name. Extend the allowlist in run-kame-command."))
                   'required (list "command")
                   'additionalProperties #f))))

(define (json-object? value)
  (hash? value))

(define (field object key [default #f])
  (if (hash? object)
      (hash-ref object key default)
      default))

(define (rpc-result id result)
  (hasheq 'jsonrpc "2.0" 'id id 'result result))

(define (rpc-error id code message [data #f])
  (hasheq 'jsonrpc "2.0"
          'id id
          'error (if data
                     (hasheq 'code code 'message message 'data data)
                     (hasheq 'code code 'message message))))

(define (tool-text-result text)
  (hasheq 'content (list (hasheq 'type "text" 'text text))))

;; Replace this example with calls into kame-mapper's existing command layer.
;; Keep the accepted commands explicit; do not eval arbitrary S-expressions here.
(define (run-kame-command command)
  (match command
    ["help"   "Supported commands: help, status"]
    ["status" "kame-mapper is ready"]
    [_        (error 'kame_command "unsupported command: ~a" command)]))

(define (handle-tool-call params)
  (define name (field params 'name))
  (define arguments (field params 'arguments (hasheq)))
  (cond
    [(not (equal? name "kame_command"))
     (rpc-error #f -32602 (format "Unknown tool: ~a" name))]
    [(not (hash? arguments))
     (rpc-error #f -32602 "Tool arguments must be a JSON object")]
    [else
     (with-handlers ([exn:fail?
                      (lambda (e)
                        ;; MCP tool failures are returned as tool results.
                        (hasheq 'content
                                (list (hasheq 'type "text" 'text (exn-message e)))
                                'isError #t))])
       (define command (field arguments 'command))
       (unless (string? command)
         (error 'kame_command "'command' must be a string"))
       (tool-text-result (run-kame-command command)))]))

;; Returns #f for notifications, which do not receive JSON-RPC responses.
(define (dispatch message)
  (define method (field message 'method))
  (define params (field message 'params (hasheq)))
  (define has-id? (hash-has-key? message 'id))
  (define id (field message 'id))
  (cond
    [(not (string? method))
     (if has-id?
         (rpc-error id -32600 "Invalid Request: method must be a string")
         #f)]
    [(equal? method "initialize")
     (define requested (field params 'protocolVersion))
     (define negotiated
       (if (member requested supported-protocol-versions)
           requested
           (car supported-protocol-versions)))
     (rpc-result id
                 (hasheq 'protocolVersion negotiated
                         'capabilities (hasheq 'tools (hasheq))
                         'serverInfo (hasheq 'name server-name
                                             'version server-version)))]
    [(equal? method "notifications/initialized") #f]
    [(equal? method "ping")
     (if has-id? (rpc-result id (hasheq)) #f)]
    [(equal? method "tools/list")
     (if has-id?
         (rpc-result id (hasheq 'tools tool-definitions))
         #f)]
    [(equal? method "tools/call")
     (if has-id?
         (let ([result (handle-tool-call params)])
           ;; handle-tool-call returns an MCP tool result or a JSON-RPC error.
           (if (hash-has-key? result 'error)
               (hasheq 'jsonrpc "2.0" 'id id 'error (field result 'error))
               (rpc-result id result)))
         #f)]
    [(string-prefix? method "notifications/") #f]
    [else
     (if has-id?
         (rpc-error id -32601 (format "Method not found: ~a" method))
         #f)]))

(define (write-response response)
  (when response
    (write-json response)
    (newline)
    (flush-output)))

(define (handle-line line)
  (with-handlers ([exn:fail:read?
                   (lambda (e)
                     (eprintf "MCP JSON parse error: ~a\n" (exn-message e))
                     (write-response (rpc-error 'null -32700 "Parse error")))]
                  [exn:fail?
                   (lambda (e)
                     (eprintf "MCP request error: ~a\n" (exn-message e))
                     (write-response (rpc-error 'null -32603 "Internal error")))])
    (define message (string->jsexpr line))
    (unless (json-object? message)
      (write-response (rpc-error 'null -32600 "Invalid Request")))
    (when (json-object? message)
      (write-response (dispatch message)))))

(define (main)
  (let loop ()
    (define line (read-line (current-input-port) 'any))
    (unless (eof-object? line)
      (unless (string=? (string-trim line) "")
        (handle-line line))
      (loop))))

(main)
