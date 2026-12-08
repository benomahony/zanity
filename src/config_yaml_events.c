/* Narrow adapter to LibYAML's event parser. No alias expansion or tag construction. */
#include <yaml.h>

typedef struct {
    int kind;
    const unsigned char *text;
    size_t length;
    size_t line;
    int plain;
} config_event_info;
typedef int (*config_event_fn)(void *, const config_event_info *);
typedef void (*config_error_fn)(void *, size_t, const char *);

enum config_event {
    CONFIG_MAP = 1, CONFIG_END_MAP, CONFIG_LIST, CONFIG_END_LIST, CONFIG_SCALAR
};

int zanity_yaml_events(const unsigned char *source, size_t length, void *context,
                       config_event_fn visit, config_error_fn problem) {
    yaml_parser_t parser;
    if (!yaml_parser_initialize(&parser)) {
        problem(context, 1, "could not initialise the YAML parser");
        return 0;
    }
    yaml_parser_set_input_string(&parser, source, length);
    int docs = 0, success = 0;
    for (;;) {
        yaml_event_t event;
        if (!yaml_parser_parse(&parser, &event)) {
            problem(context, parser.problem_mark.line + 1,
                    parser.problem ? parser.problem : "invalid YAML");
            break;
        }
        size_t line = event.start_mark.line + 1, size = 0;
        const unsigned char *scalar = NULL;
        const char *failure = NULL;
        int kind = 0, plain = 0, end = event.type == YAML_STREAM_END_EVENT;
        switch (event.type) {
        case YAML_DOCUMENT_START_EVENT:
            if (++docs > 1) failure = "write one YAML document per configuration file";
            break;
        case YAML_ALIAS_EVENT:
            failure = "use literal YAML values, not aliases";
            break;
        case YAML_MAPPING_START_EVENT:
            kind = CONFIG_MAP;
            if (event.data.mapping_start.anchor || event.data.mapping_start.tag)
                failure = "use a plain mapping without an anchor or tag";
            break;
        case YAML_MAPPING_END_EVENT: kind = CONFIG_END_MAP; break;
        case YAML_SEQUENCE_START_EVENT:
            kind = CONFIG_LIST;
            if (event.data.sequence_start.anchor || event.data.sequence_start.tag)
                failure = "use a plain list without an anchor or tag";
            break;
        case YAML_SEQUENCE_END_EVENT: kind = CONFIG_END_LIST; break;
        case YAML_SCALAR_EVENT:
            kind = CONFIG_SCALAR;
            if (event.data.scalar.anchor || event.data.scalar.tag)
                failure = "use a literal value without an anchor or tag";
            scalar = event.data.scalar.value;
            size = event.data.scalar.length;
            plain = event.data.scalar.style == YAML_PLAIN_SCALAR_STYLE;
            break;
        default: break;
        }
        if (failure) problem(context, line, failure);
        config_event_info info = {kind, scalar, size, line, plain};
        int accepted = !failure && (!kind || visit(context, &info));
        yaml_event_delete(&event);
        if (!accepted) break;
        if (end) {
            success = 1;
            break;
        }
    }
    yaml_parser_delete(&parser);
    return success;
}
