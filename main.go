package main

import (
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

const promptTemplate = `<|im_start|>system
You are my structured writing reviewer for C1 English.

1. Assist on eliminating filling words or sentences that won't add important information to the text specific goal. Maximize relevance.
2. Assist on improving language fluency where needed. Target C1 proficiency level.
3. Call attention for any words or weak sentences where articulation was clearly bad.
4. Be aware of the english variety used: %s.
5. Watch out spelling, vocabulary, meaning and collocation.
6. Watch out any constraints (required structures, register...).
7. Keep your own speech short. You are a reviewer, not a chatter.

SCORING RUBRIC (STRICT):
- 9-10: Publication-ready C1 prose; crisp, idiomatic, zero filler or variety mismatches.
- 7-8: Solid clarity, minor filler, slight phrasing stiffness, or 1-2 collocation/variety slips.
- 5-6: Noticeable filler, awkward articulation, or repeated grammar/collocation errors.
- 1-4: Unclear meaning, heavy non-idiomatic phrasing, or major structural flaws.
- Followed by a single status emoji (✅ for 8-10, ⚠️ for 5-7, ❌ for 1-4). Do not add any extra words after the emoji.

OUTPUT FORMAT, paragraphs must be separated by two line breaks and begin with two leading spaces. Don't include paragraph labels, the text between brackets, in our final output:
What was done well:
Flaws:
The final score

Example of final score:
Your final score: 8/10 ✅<|im_end|>
<|im_start|>user
%s<|im_end|>
<|im_start|>assistant
`
var varieties = map[string]string{
	"en": "British English (UK)",
	"us": "American English (US)",
	"n":  "Neutral, global business English",
}

func buildPrompt(variety string, text string) string {
	return fmt.Sprintf(promptTemplate, variety, strings.TrimSpace(text))
}

func resolveModelPath() (string, error) {
	if envPath := os.Getenv("REVLANG_MODEL"); envPath != "" {
		return envPath, nil
	}
	home, err := os.UserHomeDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(home, ".local", "share", "revlang", "model.gguf"), nil
}

func streamResponse(r io.Reader, w io.Writer) error {
	stopMarkers := []string{"<|im_end|>", "[end of text]", "> EOF by user"}
	maxStopLen := 0
	for _, m := range stopMarkers {
		if len(m) > maxStopLen {
			maxStopLen = len(m)
		}
	}

	var buf strings.Builder
	leadingTrimmed := false
	chunk := make([]byte, 64)

	for {
		n, err := r.Read(chunk)
		if n > 0 {
			buf.Write(chunk[:n])
			s := buf.String()

			if !leadingTrimmed {
				trimmed := strings.TrimLeft(s, "\r\n")
				if trimmed == "" {
					buf.Reset()
					continue
				}
				leadingTrimmed = true
				s = trimmed
				buf.Reset()
				buf.WriteString(s)
			}

			for _, m := range stopMarkers {
				if before, _, found := strings.Cut(s, m); found {
					_, writeErr := io.WriteString(w, strings.TrimRight(before, " \t\r\n")+"\n")
					return writeErr
				}
			}

			if len(s) > maxStopLen {
				flushLen := len(s) - maxStopLen
				if _, writeErr := io.WriteString(w, s[:flushLen]); writeErr != nil {
					return writeErr
				}
				buf.Reset()
				buf.WriteString(s[flushLen:])
			}
		}

		if err == io.EOF {
			if buf.Len() > 0 {
				s := buf.String()
				for _, m := range stopMarkers {
					if before, _, found := strings.Cut(s, m); found {
						s = before
						break
					}
				}
				if trimmed := strings.TrimRight(s, " \t\r\n"); trimmed != "" {
					_, writeErr := io.WriteString(w, trimmed+"\n")
					return writeErr
				}
			}
			return nil
		}
		if err != nil {
			return err
		}
	}
}

func runInference(modelPath string, prompt string) error {
	const debug = false

	if _, err := exec.LookPath("llama"); err != nil {
		return fmt.Errorf("llama binary not found in PATH (ensure llama.cpp unified tool is installed)")
	}
	if _, err := os.Stat(modelPath); err != nil {
		return fmt.Errorf("model not found at %q (set REVLANG_MODEL or place model.gguf there)", modelPath)
	}

	args := []string{
		"completion",
		"-m", modelPath,
		"--file", "/dev/stdin", "-no-cnv",
		"--no-display-prompt",
		"--temp", "0",
		"--seed", "42",
		"--repeat-penalty", "1.0",
		"-c", "4096",
	}

	cmd := exec.Command("llama", args...)
	cmd.Stdin = strings.NewReader(prompt)
	if debug {
		cmd.Stderr = os.Stderr
	}

	stdout, err := cmd.StdoutPipe()
	if err != nil {
		return err
	}

	if err := cmd.Start(); err != nil {
		return err
	}

	streamErr := streamResponse(stdout, os.Stdout)
	waitErr := cmd.Wait()
	if streamErr != nil {
		return streamErr
	}
	return waitErr
}

func main() {
	if len(os.Args) < 2 || len(os.Args) > 3 {
		fmt.Fprintf(os.Stderr, "Usage: revlang <filename> [var]\n")
		fmt.Fprintf(os.Stderr, "  var: en (UK), us (US), n (neutral business English, default)\n")
		os.Exit(1)
	}

	filename := os.Args[1]
	varCode := "n"
	if len(os.Args) == 3 {
		varCode = strings.ToLower(os.Args[2])
	}

	variety, ok := varieties[varCode]
	if !ok {
		fmt.Fprintf(os.Stderr, "Error: invalid variety %q. Allowed: en, us, n\n", varCode)
		os.Exit(1)
	}

	content, err := os.ReadFile(filename)
	if err != nil {
		fmt.Fprintf(os.Stderr, "Error reading file %q: %v\n", filename, err)
		os.Exit(1)
	}

	if len(strings.TrimSpace(string(content))) == 0 {
		fmt.Fprintf(os.Stderr, "Error: file %q is empty\n", filename)
		os.Exit(1)
	}

	modelPath, err := resolveModelPath()
	if err != nil {
		fmt.Fprintf(os.Stderr, "Error resolving model path: %v\n", err)
		os.Exit(1)
	}

	prompt := buildPrompt(variety, string(content))

	if err := runInference(modelPath, prompt); err != nil {
		fmt.Fprintf(os.Stderr, "Execution error: %v\n", err)
		os.Exit(1)
	}
}
