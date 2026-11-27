{#
  Maps recency (R) and frequency (F) scores, each 1-5 with 5 best, to a
  named segment. Every (R, F) pair falls into exactly one segment:

            F: 1-2               3              4-5
  R 4-5   New / Promising     Loyal          Champions
  R 3     Potential Loyalist  Loyal          Loyal
  R 2     Hibernating         At Risk        Cannot Lose Them
  R 1     Lost                At Risk        Cannot Lose Them
#}
{% macro rfm_segment(r, f) -%}
    case
        when {{ r }} >= 4 and {{ f }} >= 4 then 'Champions'
        when {{ r }} >= 3 and {{ f }} >= 3 then 'Loyal'
        when {{ r }} >= 4 and {{ f }} <= 2 then 'New / Promising'
        when {{ r }} = 3 and {{ f }} <= 2 then 'Potential Loyalist'
        when {{ r }} <= 2 and {{ f }} >= 4 then 'Cannot Lose Them'
        when {{ r }} <= 2 and {{ f }} = 3 then 'At Risk'
        when {{ r }} = 2 and {{ f }} <= 2 then 'Hibernating'
        else 'Lost'
    end
{%- endmacro %}
