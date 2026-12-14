angular.module('beamng.apps')
.directive('careerRepairApp', [function () {
  return {
    templateUrl: '/ui/modules/apps/careerRepairApp/app.html',
    link: function (scope) {
      scope.tree = null;
      scope.partNames = null;
      scope.partDamageData = {};
      scope.useDeep = true;
      scope.aggressiveFix = false;
      scope.attachFix = false;
      scope.safeReset = true;
      scope.partVisibility = 'All';
	  scope.partMode = 'Repair';
	  scope.enableAuto = 'false';

      const savedMinimized = localStorage.getItem('careerRepairApp_minimized');
      scope.minimized = savedMinimized === 'true';

      scope.selectedParts = {};
      scope.totalPrice = 0;
      scope.canAffordRepair = true;
      scope.undoAvailable = false;
      scope.lastPaymentAmount = 0;

      scope.isCareer = false;
      bngApi.engineLua('career_career.isActive()', function(isCareer) {
        scope.$applyAsync(() => { scope.isCareer = isCareer; });
	    scope.isCheats = !isCareer;
      });
	  scope.isCheats = !scope.isCareer;

      let lastHoveredKey = null;

      scope.hoverPart = function(node) {
        if (!node) return;
        const parts = scope.useDeep ? collectPartPaths(node) : [scope.getFullPath(node)].filter(Boolean);
        if (!parts.length) return;

        const key = parts.join('|');
        if (key === lastHoveredKey) return;
        lastHoveredKey = key;

        const luaTable = `{${parts.map(p => `'${p}'`).join(',')}}`;
        bngApi.engineLua(`extensions.partRepairMenu.selectParts(${luaTable}, nil)`);
      };

      scope.clearHoverPart = function() {
        lastHoveredKey = null;
        bngApi.engineLua(`extensions.partRepairMenu.selectParts({}, nil)`);
      };


      function collectPartPaths(node, out = []) {
        if (!node) return out;
        const fullPath = scope.getFullPath(node);
        if (fullPath) out.push(fullPath);
        if (node.children) Object.values(node.children).forEach(child => collectPartPaths(child, out));
        return out;
      }

      function findNodeById(node, id) {
        if (!node) return null;
        if (node.id === id) return node;
        if (node.children) {
          for (const child of Object.values(node.children)) {
            const result = findNodeById(child, id);
            if (result) return result;
          }
        }
        return null;
      }
      scope.findNodeById = findNodeById;

      scope.getFullPath = function(node) {
        if (!node) return null;
        let fullPath = node.chosenPartName;
        if (node.path) {
          const path = node.path.endsWith('/') ? node.path.slice(0,-1) : node.path;
          fullPath = `${path}/${node.chosenPartName}`;
        }
        return fullPath;
      };

      scope.togglePartVisibility = function() {
        scope.partVisibility = (scope.partVisibility === 'All') ? 'Damaged' : 'All';
      };
	  
	  scope.modes = ['Repair', 'Remove', 'Regenerate', 'Attach', 'Detach'];
	  scope.togglePartMode = function() {
		var currentIndex = scope.modes.indexOf(scope.partMode);
		var nextIndex = (currentIndex + 1) % scope.modes.length;
		scope.partMode = scope.modes[nextIndex];
		scope.updateTotalPrice();
	  };

      scope.getPartRepairCost = function(partId, chosenName) {
        const partInfo = scope.partNames?.[chosenName];
        if (!partInfo) return 0;
        const baseValue = partInfo.information.value || 0;
        const node = findNodeById(scope.tree, partId);
        const fullPath = scope.getFullPath(node);
        const damage = fullPath ? scope.partDamageData?.[fullPath]?.damage || 0 : 0;
        return baseValue * 0.5; // * damage;
      };

      scope.updateTotalPrice = function() {
        scope.totalPrice = Object.entries(scope.selectedParts)
          .reduce((sum, [id, name]) => sum + scope.getPartRepairCost(id, name), 0);

		if (scope.partMode != "Repair") {
			scope.totalPrice = 0;
		}
        bngApi.engineLua('career_career.isActive()', function(isCareer) {
          if (!isCareer || scope.isCheats || scope.partMode != "Repair") {
            scope.canAffordRepair = true;
            scope.$applyAsync();
            return;
          }
          const priceLua = `{money={amount=${scope.totalPrice}}}`;
          const canPayLua = `career_modules_payment.canPay(${priceLua})`;
          bngApi.engineLua(canPayLua, function(canPay) {
            scope.canAffordRepair = canPay;
            scope.$applyAsync();
          });
        });
      };
      scope.$watch('selectedParts', scope.updateTotalPrice, true);

      scope.toggleMinimized = function () {
        scope.minimized = !scope.minimized;
        localStorage.setItem('careerRepairApp_minimized', scope.minimized);
      };

	  scope.loadExt = function() {
		bngApi.engineLua('career_career.isActive()', function(isCareer) {
			scope.$applyAsync(() => {
				scope.isCareer = isCareer;
				scope.isCheats = !isCareer;
				
				const ext = isCareer ? 'extensions.load("careerpartrepair")' : 'extensions.load("partrepair")';
				bngApi.activeObjectLua(`${ext}`);
				
				if (!isCareer) {
					bngApi.activeObjectLua('extensions.partrepair.autosave', function(enableAuto) {
						scope.$applyAsync(() => { scope.enableAuto = enableAuto; });
					});
				}	
			 });
		});
	  }

	  scope.toggleAutosave = function() {
		if (!scope.isCareer) {
			bngApi.activeObjectLua(`extensions.partrepair.autosave = not extensions.partrepair.autosave`);
			bngApi.activeObjectLua('extensions.partrepair.autosave', function(enableAuto) {
				scope.$applyAsync(() => { scope.enableAuto = enableAuto; });
			});
		}
	  }

      scope.localize = function(value, depth = 0) {
          if (!value || depth > 10)
              return "";
      
          if (typeof value === "string") {
              if (value.startsWith("ui.")) {
                  return window.angular$translate.instant(value);
              }
      
              return value;
          }
      
          if (value.txt) {
              let ctx = {};
      
              for (let key in (value.ctx || {})) {
                  ctx[key] = scope.localize(value.ctx[key], depth + 1);
              }
      
              return window.angular$translate.instant(value.txt, ctx);
          }
      
          return value;
      };

      scope.loadTree = function () {
        bngApi.engineLua(
          'core_vehicle_manager.getVehicleData(be:getPlayerVehicle(0):getID())',
          function (data) {
            scope.$applyAsync(() => {
              scope.tree = data.config.partsTree;
              scope.partNames = data.vdata.activePartsData;
              function collapseNodes(node) {
                node.collapsed = true;
                if (node.children) Object.values(node.children).forEach(collapseNodes);
              }
              collapseNodes(scope.tree);
            });
          }
        );
		scope.loadExt();
		scope.updateDamage();
      };

      scope.collapseTree = function(node) {
        function collapseRecursively(n) {
          if (!n) return;
          n.collapsed = true;
          if (n.children) Object.values(n.children).forEach(collapseRecursively);
        }
        collapseRecursively(node);
        if (scope.search) scope.search.text = '';
      };

	  scope.updateDamage = function() {
        bngApi.activeObjectLua('beamstate.getPartDamageData()', function(data) {
          scope.$applyAsync(() => {
            scope.partDamageData = data || {};
            //scope.updateTotalPrice();
          });
        });		  		  
	  }

      scope.$on('damageUpdate', function () {
        scope.updateDamage();
      });

	  scope.$on('VehicleReset', function(){
		  scope.updateTotalPrice();
	  });

      scope.$on('IPRregUpdate', function (event, data) {
		if (scope.partMode != "Regenerate") return;
        scope.totalPrice = data.data;
		const canPayLua = `career_modules_payment.canPay({money={amount=${data.data}}})`;
		if (scope.isCareer) {
			bngApi.engineLua(canPayLua, function(canPay) {
				if(!scope.isCheats) {
					if (!canPay) {
						bngApi.activeObjectLua(`extensions.partregenerate.disableRegen()`)
					};
				}
			});
	    }
      });

      scope.$on('RepairVehicleChange', function () {
        scope.loadTree();
        scope.clearSelected();
        if (scope.search) scope.search.text = '';
        scope.undoAvailable = false;
      });

      scope.$on('VehicleChange', function () {
        bngApi.engineLua('extensions.load("partRepairMenu")');
        scope.loadTree();
        scope.clearSelected();
        scope.partDamageData = {};
      });

      scope.$on('RepairCheatsEnabled', function () {
        scope.isCheats = true;
      });
      scope.$on('RepairCheatsDisabled', function () {
        scope.isCheats = false;
      });

      scope.getDamageColor = function(node) {
        const fullPath = scope.getFullPath(node);
        if (!fullPath) return {};
        const damage = scope.partDamageData?.[fullPath]?.damage || 0;
        if (damage <= 0) return {};
        if (damage <= 0.25) return {'background':'rgba(200,50,50,0.4)'};
        if (damage <= 0.5) return {'background':'rgba(200,50,50,0.6)'};
        return {'background':'rgba(200,50,50,0.85)'};
      };

      scope.toggleDeep = function() { scope.useDeep = !scope.useDeep; };
      scope.toggleAggressive = function() { scope.aggressiveFix = !scope.aggressiveFix; };
      scope.toggleAttach = function() { scope.attachFix = !scope.attachFix; };
      scope.toggleSafeReset = function() { scope.safeReset = !scope.safeReset; };

      scope.saveParts = function() {
        const ext = scope.isCareer ? 'extensions.careerpartrepair' : 'extensions.partrepair';
        bngApi.activeObjectLua(`${ext}.save()`);
      };

      scope.loadParts = function() {
        const ext = scope.isCareer ? 'extensions.careerpartrepair' : 'extensions.partrepair';
        bngApi.activeObjectLua(`${ext}.load(nil, ${scope.safeReset})`);
      };

      scope.refuel = function() {
        const ext = scope.isCareer ? 'extensions.careerpartrepair' : 'extensions.partrepair';
        bngApi.activeObjectLua(`${ext}.refuel()`);
      };

      scope.getSelectedParts = function() { return Object.keys(scope.selectedParts); };
	 
      scope.clearSelected = function() {
        scope.selectedParts = {};
        scope.updateTotalPrice();
      };
      scope.removeSelected = function(partId) {
        delete scope.selectedParts[partId];
        scope.updateTotalPrice();
		scope.clearHoverPart();				   
      };

      scope.undoParts = function() {
        const ext = scope.isCareer ? 'extensions.careerpartrepair' : 'extensions.partrepair';
		if (scope.partMode == 'Repair' && scope.undoAvailable) {
          bngApi.activeObjectLua(`${ext}.undo()`);
		  bngApi.engineLua('career_career.isActive()', function(isCareer) {
		    if (isCareer && scope.lastPaymentAmount > 0) {
		  	  const refundLua = `{money=${scope.lastPaymentAmount}}`;
			  const reasonLua = `{tags={"repair"},label="Refunded Repair"}`;
			  bngApi.engineLua(`career_modules_playerAttributes.addAttributes(${refundLua}, ${reasonLua})`);
			  bngApi.engineLua(`guihooks.trigger("toastrMsg", {type="success", title="$${scope.lastPaymentAmount} Refunded", msg=""})`)			  
			  scope.lastPaymentAmount = 0;
			  scope.undoAvailable = false;
			}
		  });
		  return;
		}
		if (scope.partMode == "Remove" && scope.undoAvailable) {
			bngApi.engineLua(`extensions.partRemove.undo()`);
			scope.undoAvailable = false;
		}
		
		if (scope.partMode == "Regenerate" && scope.undoAvailable) {
			bngApi.activeObjectLua(`extensions.partregenerate.undo()`);
			scope.undoAvailable = false;
		}
		if (scope.partMode == "Attach" && scope.undoAvailable) {
			bngApi.activeObjectLua(`${ext}.undo()`);
			scope.undoAvailable = false;
		}
		if (scope.partMode == "Detach" && scope.undoAvailable) {
			bngApi.activeObjectLua(`${ext}.undo()`);
			scope.undoAvailable = false;
		}
        scope.updateTotalPrice();		
      };

      scope.repairSelected = function() {
        const selected = Object.keys(scope.selectedParts);
        if (!selected.length) return;

        const deepArg = scope.useDeep ? "'deep'" : "''";
        const aggressiveArg = scope.aggressiveFix ? "true" : "false";
        const attachArg = scope.attachFix ? "true" : "false";
        const safeResetArg = scope.safeReset ? "true" : "false";
        const luaTable = `{${selected.map(p => `'${p}'`).join(",")}}`;

        bngApi.engineLua('career_career.isActive()', function(isCareer) {
          const ext = isCareer ? 'extensions.careerpartrepair' : 'extensions.partrepair';
		  
		  if (scope.partMode == 'Remove') {
			  bngApi.engineLua(`extensions.partRemove.removeParts(${luaTable})`)
			  scope.undoAvailable = true;
			  return;
		  }

		  if (scope.partMode == 'Attach') {
              bngApi.activeObjectLua(`${ext}.fixBeams(${luaTable}, ${deepArg}, ${aggressiveArg}, ${safeResetArg})`);
			  //scope.undoAvailable = true;
			  return;
		  }

		  if (scope.partMode == 'Detach') {
              bngApi.activeObjectLua(`${ext}.detachPart(${luaTable})`);
			  scope.undoAvailable = true;
			  return;
		  }
		  
		  if (scope.partMode == 'Regenerate') {
			  bngApi.activeObjectLua(`extensions.partregenerate.regenerate(${luaTable}, ${scope.isCheats})`)
			  scope.undoAvailable = true;
			  return;
		  }
		  
		  if (scope.partMode == 'Repair') {
              if (!isCareer) {
                bngApi.activeObjectLua(`${ext}.fixPart(${luaTable}, ${deepArg}, ${aggressiveArg}, ${safeResetArg}, ${attachArg})`);
                scope.undoAvailable = true;
                scope.$applyAsync();

				//if (!scope.isCheats) {
				bngApi.engineLua(`extensions.rally_rallyRepair.handleRepairCost(${scope.totalPrice})`)

                return;
              }
		      
              const priceLua = `{money={amount=${scope.totalPrice}}}`;
              const reasonLua = `{tags={"repair"},label="Repair Costs"}`;
              const canPayLua = `career_modules_payment.canPay(${priceLua})`;
		      
              bngApi.engineLua(canPayLua, function(canPay) {
			    if(!scope.isCheats) {
                  if (!canPay) {
					  bngApi.engineLua(`guihooks.trigger("toastrMsg", {type="error", title="Can't Afford Repair", msg=""})`)
					  return
				  };
                  bngApi.engineLua(`career_modules_payment.pay(${priceLua}, ${reasonLua})`);
				  bngApi.engineLua(`guihooks.trigger("toastrMsg", {type="success", title="$${scope.totalPrice} Repair", msg=""})`)
				  
                  scope.lastPaymentAmount = scope.totalPrice;
		        }
		      
                bngApi.engineLua(`career_modules_inventory.updatePartConditionsOfSpawnedVehicles()`);
                bngApi.activeObjectLua(`${ext}.fixPart(${luaTable}, ${deepArg}, ${aggressiveArg}, ${safeResetArg}, ${attachArg})`);
		      
                scope.undoAvailable = true;
                scope.$applyAsync();
              });
		  }
        });
      };

      scope.loadTree();
    }
  };
}])

.directive('partTree', function() {
  return {
    scope: { 
      node: '=',
      partNames: '=',
      search: '=',
      selectedParts: '=',
      partDamageData: '=',
      partVisibility: '=',
	  partMode: '=',
      side: '=',
      onHover: '&?',
      onLeave: '&?'
    },
    template: `
      <div style="margin-left:6px;" ng-if="node && matchesSearch(node)">
        <div class="tree-row">
          <span ng-if="partNames[node.chosenPartName]"
                ng-click="toggleSelection(node, $event)"
                ng-mouseenter="onHover && onHover({node: node})"
                ng-mouseleave="onLeave && onLeave()"
                class="list-button"
                ng-style="getDamageColor(node)">
            {{localize(partNames[node.chosenPartName].information.name) || node.chosenPartName || node.id}}
          </span>

          <span ng-if="node.children"
                class="tree-control add"
				style="left:-4px; top:6px;"						
                ng-click="addAllChildren(node); $event.stopPropagation();">+</span>

          <span ng-if="node.children"
                class="tree-control arrow"
				style="left:18px; top:6px;"						  
                ng-click="toggle(node); $event.stopPropagation();">
            {{ node.collapsed ? '▶' : '▼' }}
          </span>
        </div>

        <div ng-if="node.children && !node.collapsed" style="margin-left:12px; margin-top:2px;">
          <part-tree ng-repeat="(k, child) in node.children"
                     node="child"
                     part-names="partNames"
                     search="search"
                     selected-parts="selectedParts"
                     part-damage-data="partDamageData"
                     part-visibility="partVisibility"
                     side="side"
                     on-hover="onHover({node: node})"
                     on-leave="onLeave()">
          </part-tree>
        </div>
      </div>
    `,
    link: function(scope) {
      scope.toggle = function(node) { node.collapsed = !node.collapsed; if(scope.search) scope.search.text=''; };

      scope.toggleSelection = function(node, $event) {
        $event.stopPropagation();
        const partId = node.id;
        if (!partId) return;
        if(scope.side==='left') scope.selectedParts[partId]=node.chosenPartName;
			
        else if(scope.side==='right') delete scope.selectedParts[partId];
      };

      scope.addAllChildren = function(node) {
        function addRecursively(n) {
          if(n.id && n.chosenPartName) scope.selectedParts[n.id]=n.chosenPartName;
          if(n.children) Object.values(n.children).forEach(addRecursively);
        }
        addRecursively(node);
      };

      scope.getFullPath = function(node) {
        if(!node) return null;
        let fullPath = node.chosenPartName;
        if(node.path) {
          const path = node.path.endsWith('/') ? node.path.slice(0,-1) : node.path;
          fullPath = `${path}/${node.chosenPartName}`;
        }
        return fullPath;
      };
      scope.getDamageColor = function(node) {
        const fullPath = scope.getFullPath(node);
        if(!fullPath) return {};
        const damage = scope.partDamageData?.[fullPath]?.damage || 0;
        if(damage<=0) return {};
        if(damage<=0.25) return {'background':'rgba(200,50,50,0.4)'};
        if(damage<=0.5) return {'background':'rgba(200,50,50,0.6)'};
        return {'background':'rgba(200,50,50,0.85)'};
      };

      scope.localize = function(value, depth = 0) {
          if (!value || depth > 10)
              return "";
      
          if (typeof value === "string") {
              if (value.startsWith("ui.")) {
                  return window.angular$translate.instant(value);
              }
      
              return value;
          }
      
          if (value.txt) {
              let ctx = {};
      
              for (let key in (value.ctx || {})) {
                  ctx[key] = scope.localize(value.ctx[key], depth + 1);
              }
      
              return window.angular$translate.instant(value.txt, ctx);
          }
      
          return value;
      };

      scope.matchesSearch = function(node) {
        if (!scope.search) scope.search = {};
        const term = (scope.search.text || '').toLowerCase();
        const searchMatch = !term ||
          (node.id || '').toLowerCase().includes(term) ||
          (scope.localize(scope.partNames[node.chosenPartName]?.information?.name).toLowerCase() || '').includes(term);

        let childrenMatch = false;
        if (node.children)
          childrenMatch = Object.values(node.children).some(child => scope.matchesSearch(child));

        const fullPath = scope.getFullPath(node);
        const isDamaged = !!(fullPath && scope.partDamageData?.[fullPath]?.damage > 0);

        if (term && (searchMatch || childrenMatch)) node.collapsed = false;

        if (scope.partVisibility === 'Damaged')																
          return searchMatch && (isDamaged || childrenMatch);
		 
        return searchMatch || childrenMatch;
      };
    }
  };
});
